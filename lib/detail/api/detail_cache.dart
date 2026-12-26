import 'dart:collection';

import 'package:clock/clock.dart';

import 'detail_models.dart';

/// Short-lived, account-scoped LRU of post details and first-page comments.
///
/// Entries are keyed by `(scope, postId)`; callers must pass a non-null
/// account scope so accounts never share entries. Any mutation of a post
/// calls [invalidatePost], which also defeats in-flight fetches that began
/// before the mutation.
class PostDetailCache {
  PostDetailCache(
      {this.maxEntries = 40, this.ttl = const Duration(minutes: 3)});
  static final shared = PostDetailCache();
  final int maxEntries;
  final Duration ttl;
  final _entries = LinkedHashMap<String, _CachedPost>();
  final _epochs = <String, int>{};
  int _globalEpoch = 0;

  static String _key(String scope, String id) => '$scope\u0000$id';

  /// Token to pass back to [putDetail]/[putComments]; changes on invalidation.
  int epoch(String id) => _globalEpoch * 1000003 + (_epochs[id] ?? 0);

  _CachedPost? _fresh(String scope, String id) {
    final key = _key(scope, id);
    final entry = _entries.remove(key);
    if (entry == null) return null;
    entry.prune(clock.now(), ttl);
    if (entry.detail == null && entry.comments == null) return null;
    _entries[key] = entry;
    return entry;
  }

  PostDetail? detail(String scope, String id) => _fresh(scope, id)?.detail;
  DetailEntries? comments(String scope, String id) =>
      _fresh(scope, id)?.comments;

  _CachedPost _slot(String scope, String id) {
    final key = _key(scope, id);
    final entry = _entries.remove(key) ?? _CachedPost();
    _entries[key] = entry;
    while (_entries.length > maxEntries) {
      _entries.remove(_entries.keys.first);
    }
    return entry;
  }

  void putDetail(String scope, String id, PostDetail detail, int token) {
    if (token != epoch(id)) return;
    _slot(scope, id)
      ..detail = detail
      ..detailAt = clock.now();
  }

  void putComments(String scope, String id, DetailEntries comments, int token) {
    if (token != epoch(id)) return;
    _slot(scope, id)
      ..comments = comments
      ..commentsAt = clock.now();
  }

  /// Drops [id] for every account scope.
  void invalidatePost(String id) {
    _epochs[id] = (_epochs[id] ?? 0) + 1;
    final suffix = '\u0000$id';
    _entries.removeWhere((key, _) => key.endsWith(suffix));
  }

  void clear() {
    _globalEpoch++;
    _entries.clear();
  }
}

class _CachedPost {
  PostDetail? detail;
  DetailEntries? comments;
  DateTime? detailAt, commentsAt;
  void prune(DateTime now, Duration ttl) {
    if (detailAt == null || now.difference(detailAt!) >= ttl) detail = null;
    if (commentsAt == null || now.difference(commentsAt!) >= ttl) {
      comments = null;
    }
  }
}
