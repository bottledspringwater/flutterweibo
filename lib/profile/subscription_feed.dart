import 'package:flutter/foundation.dart';

import '../diagnostics/diagnostic_log.dart';
import '../feed/feed_data.dart';
import '../l10n/copy.dart';
import '../performance/background_work.dart';

/// Merges independent profile and Special Follow pages without dropping their
/// unconsumed rows. Ordinary rows with numeric IDs or dates establish each
/// source's watermark; pinned rows never advance it.
///
/// Numeric Weibo status IDs are ordered newest first, including mobile rows
/// whose relative timestamps cannot be parsed. This assumes increasing IDs and
/// ordinary upstream pages running newest to oldest. Nonnumeric IDs fall back
/// to dates in a separate group. Unseen out-of-order rows cannot be guaranteed.
/// A source unavailable on its first page permits a partial feed with an error;
/// recovering that source can insert newer rows into the displayed timeline.
class SubscriptionFeedController extends ChangeNotifier {
  SubscriptionFeedController({
    required this.loadUser,
    required this.loadSpecial,
    this.pageSize = 20,
  }) : assert(pageSize > 0);

  final Future<FeedPage> Function(String, FeedCursor?) loadUser;
  final Future<FeedPage> Function(FeedCursor?) loadSpecial;
  final int pageSize;
  List<String> _userIds = [];
  bool _includeSpecial = true;
  List<_Source> _sources = [];
  final List<WeiboPost> _posts = [];
  final Set<String> _seen = {};
  bool _loading = false, _attempted = false, _disposed = false;
  int _generation = 0, _pages = 0;
  DateTime? lastRefreshedAt;
  List<WeiboPost>? _stagedPosts;
  FeedException? _error;

  List<WeiboPost> get posts => List.unmodifiable(_stagedPosts ?? _posts);
  bool get loading => _loading;
  bool get attempted => _attempted;
  bool get hasMore => _sources.any((source) =>
      !source.ended || source.buffer.any((post) => !_seen.contains(post.id)));
  FeedException? get error => _error;

  /// Rate limits and expired sessions affect every source alike: stop issuing
  /// further requests in this load instead of hammering the remaining sources.
  bool get _halted =>
      _error != null && (_error!.rateLimited || _error!.needsSession);

  /// A started source whose pages carry no orderable row (e.g. pinned-only)
  /// stops blocking healthy sources after this many pages.
  static const _maxNullWatermarkPages = 2;

  /// Gentle spacing between consecutive source requests on one worker.
  static const _sourceSpacing = Duration(milliseconds: 120);
  int get pages => _pages;
  int get loadedPages => _pages;
  bool isRefreshStale(Duration maxAge, {DateTime? now}) =>
      !_attempted ||
      lastRefreshedAt == null ||
      (now ?? DateTime.now()).difference(lastRefreshedAt!) >= maxAge;

  void configure(List<String> userIds, {required bool includeSpecial}) {
    if (_disposed) return;
    final ids = userIds
        .where((id) => RegExp(r'^[1-9]\d*$').hasMatch(id))
        .toSet()
        .toList();
    if (listEquals(ids, _userIds) &&
        includeSpecial == _includeSpecial &&
        _sources.isNotEmpty) return;
    _userIds = ids;
    _includeSpecial = includeSpecial;
    _reset();
    notifyListeners();
  }

  void _reset() {
    _generation++;
    _sources = [
      for (final id in _userIds) _Source(id),
      if (_includeSpecial) _Source(null)
    ];
    _posts.clear();
    _seen.clear();
    _stagedPosts = null;
    _loading = false;
    _attempted = false;
    _pages = 0;
    lastRefreshedAt = null;
    _error = null;
  }

  Future<void> refresh() async {
    if (_disposed || _loading) return;
    final previousPosts = List<WeiboPost>.of(_posts);
    final previousSeen = Set<String>.of(_seen);
    final previousSources = List<_Source>.of(_sources);
    final previousPages = _pages;
    final previousRefreshedAt = lastRefreshedAt;
    _reset();
    if (previousPosts.isNotEmpty) {
      _stagedPosts = previousPosts;
    }
    final generation = _generation;
    await _load(isRefresh: true);
    if (_disposed || generation != _generation) return;
    if (_posts.isEmpty && _error != null && previousPosts.isNotEmpty) {
      // Keep the previously loaded chronological reading window intact when a
      // refresh fails completely.
      _posts.addAll(previousPosts);
      _seen.addAll(previousSeen);
      _sources = previousSources;
      _pages = previousPages;
      lastRefreshedAt = previousRefreshedAt;
    }
    _stagedPosts = null;
    notifyListeners();
  }

  Future<void> loadMore() => _error != null ? Future.value() : _load();

  Future<void> retry() {
    if (_disposed || _loading) return Future.value();
    _error = null;
    for (final source in _sources) {
      source.failed = false;
    }
    return _load();
  }

  Future<void> _load({bool isRefresh = false}) async {
    if (_disposed || _loading || (_attempted && !hasMore)) return;
    final generation = _generation;
    _loading = true;
    _attempted = true;
    notifyListeners();
    var emitted = 0;
    try {
      // Bound work for empty or pinned-only pages while keeping their cursors
      // live. A later automatic page continues from the retained progress.
      for (var round = 0; round < 5 && emitted < pageSize; round++) {
        if (_disposed || generation != _generation) return;
        if (_halted) break;
        if (round > 0 && useBackgroundWork) {
          await Future<void>.delayed(const Duration(milliseconds: 150));
          if (_disposed || generation != _generation) return;
        }
        final initial = _sources
            .where((source) => !source.started && !source.failed)
            .toList();
        if (initial.isNotEmpty) {
          await _fetchSources(initial, generation);
          if (_disposed || generation != _generation) return;
          if (_halted) break;
        }
        for (final source in _sources) {
          source.buffer.removeWhere((post) => _seen.contains(post.id));
        }
        final candidates = [for (final source in _sources) ...source.buffer]
          ..sort(_compare);
        if (candidates.isEmpty) {
          final active = _sources
              .where((source) => !source.ended && !source.failed)
              .toList();
          if (active.isEmpty) break;
          await _fetchSources(active, generation);
          continue;
        }
        final candidate = candidates.first;
        final blockers = _sources.where((source) {
          if (source.ended) return false;
          // Allow results from healthy sources when another source could not
          // load even its first page. Keep its failure and cursor for retry.
          if (source.failed && !source.started) return false;
          // Bound blocking by a source that keeps returning no orderable row
          // so healthy sources can still emit.
          if (source.watermark == null &&
              source.started &&
              source.nullWatermarkPages >= _maxNullWatermarkPages) {
            return false;
          }
          return source.watermark == null ||
              _compare(candidate, source.watermark!) > 0;
        }).toList();
        if (blockers.isNotEmpty) {
          final fetchable = blockers.where((source) => !source.failed).toList();
          if (fetchable.isEmpty) break;
          await _fetchSources(fetchable, generation);
          continue;
        }
        if (_seen.add(candidate.id)) {
          _posts.add(candidate);
          emitted++;
        }
        // Emitting rows is local work, not a network round. Keep the request
        // bound from truncating a large cached page.
        round--;
      }
      if (!_disposed && generation == _generation) {
        _posts.sort(_compare);
        // A load that emitted nothing is not a page; keeping the counter
        // stable prevents auto-pagination from spinning on empty rounds.
        if (emitted > 0) _pages++;
        if (isRefresh && _error == null) {
          lastRefreshedAt = DateTime.now();
        }
      }
    } finally {
      if (!_disposed && generation == _generation) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  Future<void> _fetchSources(List<_Source> sources, int generation) async {
    var index = 0;
    Future<void> worker() async {
      var first = true;
      while (index < sources.length &&
          !_disposed &&
          generation == _generation &&
          !_halted) {
        if (!first && useBackgroundWork) {
          await Future<void>.delayed(_sourceSpacing);
          if (_disposed || generation != _generation || _halted) return;
          if (index >= sources.length) return;
        }
        first = false;
        final source = sources[index++];
        final cursor = source.cursor;
        try {
          final result = source.uid == null
              ? await loadSpecial(cursor)
              : await loadUser(source.uid!, cursor);
          if (_disposed || generation != _generation) return;
          source.started = true;
          source.failed = false;
          for (final post in result.posts) {
            if (post.id.isEmpty) continue;
            if (!_seen.contains(post.id) &&
                !source.buffer.any((old) => old.id == post.id)) {
              source.buffer.add(post);
            }
            if (post.pinned != true &&
                (_numericId(post) != null || post.createdAt != null) &&
                (source.watermark == null ||
                    _compare(post, source.watermark!) > 0)) {
              source.watermark = post;
            }
          }
          if (source.watermark == null) {
            source.nullWatermarkPages++;
          }
          final next = result.next;
          final key = next == null ? null : _cursorKey(next);
          source.ended = next == null ||
              next.sameAs(cursor) ||
              source.visited.contains(key);
          if (key != null) source.visited.add(key);
          source.cursor = source.ended ? null : next;
        } catch (failure) {
          if (_disposed || generation != _generation) return;
          source.failed = true;
          final classified = classifyUnexpectedError(
            failure,
            fallbackMessage: Copy.unableToLoadCheckYourConnectionAnd,
            diagnostics: DiagnosticLog.app,
          );
          final current = _error;
          // Prefer actionable rate-limit (then session) errors over generic
          // per-source failures so callers back off correctly.
          if (current == null ||
              (classified.rateLimited && !current.rateLimited) ||
              (classified.needsSession &&
                  !current.needsSession &&
                  !current.rateLimited)) {
            _error = classified;
          }
        }
      }
    }

    await Future.wait(
        [for (var i = 0; i < sources.length && i < 2; i++) worker()]);
  }

  static String _cursorKey(FeedCursor cursor) {
    final keys = cursor.parameters.keys.toList()..sort();
    return Uri(queryParameters: {
      for (final key in keys) key: cursor.parameters[key]!
    }).query;
  }

  static BigInt? _numericId(WeiboPost post) {
    final id = BigInt.tryParse(post.id);
    return id != null && id > BigInt.zero ? id : null;
  }

  static int _compare(WeiboPost a, WeiboPost b) {
    final ai = _numericId(a), bi = _numericId(b);
    if (ai != null && bi != null) return bi.compareTo(ai);
    // Separate groups keep comparison transitive when only one ID is numeric.
    if (ai != null || bi != null) return ai != null ? -1 : 1;
    final at = a.createdAt, bt = b.createdAt;
    if (at != null && bt != null) {
      final time = bt.compareTo(at);
      if (time != 0) return time;
    } else if (at != null || bt != null) {
      return at != null ? -1 : 1;
    }
    return b.id.compareTo(a.id);
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    super.dispose();
  }
}

class _Source {
  _Source(this.uid);
  final String? uid;
  final List<WeiboPost> buffer = [];
  final Set<String> visited = {};
  FeedCursor? cursor;
  WeiboPost? watermark;
  bool started = false, ended = false, failed = false;
  int nullWatermarkPages = 0;
}
