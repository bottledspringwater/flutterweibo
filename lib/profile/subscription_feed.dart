import 'package:clock/clock.dart';
import '../session/request_scheduler.dart';
import 'package:flutter/foundation.dart';

import '../diagnostics/diagnostic_log.dart';
import '../feed/feed_data.dart';
import '../l10n/copy.dart';
import '../performance/background_work.dart';
import '../performance/fast_patterns.dart';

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
  bool get _halted => _error != null && stopsFetch(_error!);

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
    final ids = userIds.where(isPositiveNumericId).toSet().toList();
    if (listEquals(ids, _userIds) &&
        includeSpecial == _includeSpecial &&
        _sources.isNotEmpty) return;
    _offset = 0;
    _userIds = ids;
    _includeSpecial = includeSpecial;
    _reset();
    notifyListeners();
  }

  // Never walk the entire subscription list to render the first screen.
  static const batchSize = 4;
  int _offset = 0;
  final _previews = <String, Set<String>>{};

  void seedLocal(Iterable<WeiboPost> posts) {
    if (_disposed || _attempted) return;
    final allowed = _userIds.toSet();
    for (final post in posts) {
      if (post.id.isNotEmpty &&
          allowed.contains(post.authorUid) &&
          _seen.add(post.id)) {
        _posts.add(post);
        _previews.putIfAbsent(post.authorUid!, () => {}).add(post.id);
      }
    }
    _posts.sort(_compare);
    notifyListeners();
  }

  void _reset() {
    _generation++;
    _sources = [
      if (_includeSpecial) _Source(null),
      for (var i = 0; i < _userIds.length; i++)
        _Source(_userIds[(i + _offset) % _userIds.length]),
    ];
    _posts.clear();
    _previews.clear();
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
    // Special-only authors must be verified again. Do not stage them
    // during refresh or restore an old relationship on network failure.
    final local = _userIds.toSet();
    final previousPosts =
        _posts.where((p) => local.contains(p.authorUid)).toList();
    final previousPages = _pages;
    final previousRefreshedAt = lastRefreshedAt;
    _reset();
    final width = batchSize - (_includeSpecial ? 1 : 0);
    if (_userIds.length > width) _offset = (_offset + width) % _userIds.length;
    if (previousPosts.isNotEmpty) {
      _stagedPosts = previousPosts;
    }
    final generation = _generation;
    await _load(isRefresh: true);
    if (_disposed || generation != _generation) return;
    if (_posts.isEmpty && _error != null && previousPosts.isNotEmpty) {
      // Keep the failed sources retryable, not their obsolete cursors.
      _posts.addAll(previousPosts);
      _seen.addAll(previousPosts.map((p) => p.id));
      for (final post in previousPosts) {
        _previews.putIfAbsent(post.authorUid!, () => {}).add(post.id);
      }
      _pages = previousPages;
      lastRefreshedAt = previousRefreshedAt;
    } else {
      // Keep local rows only for subscribed sources not refreshed this round.
      final pending = _sources
          .where((s) => !s.started)
          .map((s) => s.uid)
          .whereType<String>()
          .toSet();
      for (final post in previousPosts) {
        if (pending.contains(post.authorUid) && _seen.add(post.id)) {
          _posts.add(post);
          _previews.putIfAbsent(post.authorUid!, () => {}).add(post.id);
        }
      }
      _posts.sort(_compare);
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
    var remaining = batchSize;
    var specialFetched = false;
    Future<bool> batch(Iterable<_Source> sources) async {
      final selected = sources
          .where((s) => s.uid != null || !specialFetched)
          .take(remaining)
          .toList();
      if (selected.isEmpty) return false;
      remaining -= selected.length;
      specialFetched |= selected.any((s) => s.uid == null);
      await _fetchSources(selected, generation);
      return true;
    }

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
        if (initial.isNotEmpty && remaining > 0) {
          await batch(initial);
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
          if (!await batch(active)) break;
          continue;
        }
        final candidate = candidates.first;
        final blockers = _sources.where((source) {
          if (source.ended || !source.started) return false;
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
          if (await batch(fetchable)) continue;
          // A partial batch is re-sorted as subsequent sources arrive.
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
          final result = await ReadDemand.whileCurrent(
              () => !_disposed && generation == _generation && !_halted,
              () => source.uid == null
                  ? loadSpecial(cursor)
                  : loadUser(source.uid!, cursor));
          if (_disposed || generation != _generation) return;
          if (!source.started && source.uid != null) {
            // Replace local previews atomically once this author's first page
            // is available, including when a post was edited or removed.
            final localIds = _previews.remove(source.uid);
            if (localIds != null) {
              _posts.removeWhere((p) => localIds.contains(p.id));
              _seen.removeAll(localIds);
            }
          }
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
          final ids = result.posts
              .map((p) => p.id)
              .where((id) => id.isNotEmpty)
              .toList()
            ..sort();
          final repeated =
              ids.isNotEmpty && !source.signatures.add(ids.join(','));
          final next = result.next;
          final key = next == null ? null : _cursorKey(next);
          source.ended = repeated ||
              next == null ||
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
  final Set<String> visited = {}, signatures = {};
  FeedCursor? cursor;
  WeiboPost? watermark;
  bool started = false, ended = false, failed = false;
  int nullWatermarkPages = 0;
}

typedef _ReadJson = Future<Map<String, dynamic>> Function(Uri);

/// Only the subscription reader uses these answers. Profile editors and
/// write preflights always read live state.
class SpecialFollowCache {
  static const ttl = Duration(hours: 24);
  static final _accounts = <String, SpecialFollowCache>{};
  static void invalidate(String uid) => _accounts.remove(uid);
  static void clear() => _accounts.clear();
  static void observeDirectory(String owner, Map<String, dynamic> json) {
    if (owner.isNotEmpty && weiboFlag(json['ok']) == true) {
      _for(owner)._directory(json);
    }
  }
  static SpecialFollowCache _for(String uid) =>
      _accounts.putIfAbsent(uid, SpecialFollowCache.new);

  final _pendingProfiles = <Uri, Future<Map<String, dynamic>>>{};
  final _verified = <String, (DateTime, Map<String, dynamic>)>{};
  int _directoryRevision = 0;
  String? _listId;
  (DateTime, Set<String>)? _members;
  Future<Set<String>?>? _pending;
  bool _attempted = false;

  static bool _fresh(DateTime at) {
    final age = clock.now().difference(at);
    return !age.isNegative && age < ttl;
  }

  static Future<Map<String, dynamic>> read(
      String owner, Uri uri, _ReadJson get) async {
    if (owner.isEmpty || uri.host != 'weibo.com') return get(uri);
    final cache = _for(owner);
    if (uri.path == '/ajax/feed/allGroups') {
      final json = await get(uri);
      if (weiboFlag(json['ok']) == true) cache._directory(json);
      return json;
    }
    final uid = uri.queryParameters['uid'];
    if ((uri.path != '/ajax/profile/detail' && uri.path != '/ajax/profile/info') ||
        uid == null ||
        !isPositiveNumericId(uid)) return get(uri);
    final hit = cache._verified[uid];
    if (hit != null && _fresh(hit.$1)) return hit.$2;
    return cache._pendingProfiles.putIfAbsent(uri, () {
      late final Future<Map<String, dynamic>> pending;
      pending = cache._readProfile(uid, uri, get).whenComplete(() {
        if (cache._pendingProfiles[uri] == pending) {
          cache._pendingProfiles.remove(uri);
        }
      });
      return pending;
    });
  }

  Future<Map<String, dynamic>> _readProfile(
      String uid, Uri uri, _ReadJson get) async {
    final revision = _directoryRevision;
    final members = await _resolve(get);
    Map<String, dynamic> answer(bool special) => {
          'ok': 1,
          'data': {
            'uid': uid,
            'special_follow': special,
            'user': {'idstr': uid, 'special_follow': special},
          },
        };

    if (members != null) return answer(members.contains(uid));
    final result = await get(uri);
    final data = asMap(result['data']);
    final user = asMap(data['user']);
    final ids = [data['uid'], user['idstr'], user['id']];
    final special = weiboFlag(data['special_follow'] ?? user['special_follow']);
    if (revision == _directoryRevision &&
        weiboFlag(result['ok']) == true &&
        ids.every((id) => id == null || '$id' == uid) &&
        special != null) {
      _verified.removeWhere((_, entry) => !_fresh(entry.$1));
      _verified[uid] = (clock.now(), answer(special));
    }
    return result;
  }

  void _directory(Map<String, dynamic> json) {
    final groups = json['groups'] ?? asMap(json['data'])['groups'];
    if (groups is! List) return;
    String? id;
    for (final section in groups) {
      final rows = asMap(section)['group'];
      if (rows is! List) continue;
      for (final raw in rows) {
        final row = asMap(raw);
        if ((row['title'] ?? row['name']) != '特别关注') continue;
        final candidate =
            '${row['list_id'] ?? row['idstr'] ?? row['gid'] ?? ''}';
        if (isPositiveNumericId(candidate)) id = candidate;
      }
    }
    if (id != _listId) {
      _listId = id;
      _directoryRevision++;
      _pendingProfiles.clear();
      _members = null;
      _pending = null;
      _verified.clear();
    }
    _attempted = false;
  }

  Future<Set<String>?> _resolve(_ReadJson get) async {
    final id = _listId;
    if (id == null) return null;
    final hit = _members;
    if (hit != null && _fresh(hit.$1)) return hit.$2;
    if (_pending != null) return _pending;
    if (_attempted && hit == null) return null;
    return _pending = _resolveList(id, get);
  }

  Future<Set<String>?> _resolveList(String id, _ReadJson get) async {
    _attempted = true;
    _members = null;
    try {
      final ids = await _loadMembers(id, get);
      if (id != _listId || ids == null) return null;
      _members = (clock.now(), ids);
      return ids;
    } catch (error) {
      if (stopsFetch(error)) rethrow;
      return null;
    } finally {
      if (id == _listId) _pending = null;
    }
  }

  Future<Set<String>?> _loadMembers(String id, _ReadJson get) async {
    final result = <String>{};
    for (var page = 1; page <= 10; page++) {
      final json = await get(Uri.https('weibo.com',
          '/ajax/profile/getGroupMembers', {'list_id': id, 'page': '$page'}));
      requireSuccess(json);
      final data = json['data'] is Map ? asMap(json['data']) : json;
      final rows = data['users'] ?? json['users'];
      if (rows is! List) return null;
      for (final raw in rows) {
        final row = asMap(raw);
        final uid = '${row['idstr'] ?? row['id'] ?? ''}';
        if (!isPositiveNumericId(uid) || !result.add(uid))
          return null;
      }
      final total = integer(data['total_number'] ?? json['total_number']);
      final next = integer(data['next_cursor'] ?? json['next_cursor']);
      if (next == 0 ||
          rows.isEmpty ||
          (next == null && total == result.length)) {
        return total == null || total == result.length ? result : null;
      }
    }
    return null;
  }
}
