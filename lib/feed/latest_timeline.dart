import '../reading/reading_store.dart';
import '../session/weibo_site.dart';
import 'feed_data.dart';
import 'post_snapshot.dart';

typedef TimelineGap = ({String beforeId, FeedCursor? cursor});

/// Preserves known adjacent batches and records boundaries where continuity
/// could not be confirmed. List order comes from the chronological endpoint.
class LatestTimeline {
  static const maxPosts = 500;
  List<WeiboPost> posts = [];
  final gaps = <String, FeedCursor?>{};
  FeedCursor? older;
  String? anchor;

  void restore(Map<String, dynamic> data, {List<WeiboPost>? decodedPosts}) {
    // Keep the first overflow post until _trim can inspect its gap.
    posts = (decodedPosts ?? ReadingStore.decodePosts(data['posts']))
        .take(maxPosts + 1)
        .toList();
    final savedAnchor = data['anchor'];
    anchor = savedAnchor is String ? savedAnchor : null;
    older = _cursor(data['older'], data['olderMeta']);
    final gapMeta = asMap(data['gapMeta']);
    final savedGaps = asMap(data['gaps']);
    gaps.clear();
    for (final post in posts) {
      final id = post.id;
      if (savedGaps.containsKey(id)) {
        gaps[id] = _cursor(savedGaps[id], gapMeta[id]);
      }
    }
    _trim();
  }

  static FeedCursor? _cursor(Object? raw, Object? metadata) {
    final saved = asMap(raw);
    final parameters = saved['parameters'] ?? saved['params'];
    final fields = parameters is Map ? asMap(parameters) : saved;
    if (fields.isEmpty || fields.values.any((value) => value is! String)) {
      return null;
    }
    final rawMeta =
        metadata ?? (parameters is Map ? saved['meta'] ?? saved : null);
    if (rawMeta != null && rawMeta is! Map) return null;
    final meta = asMap(rawMeta);
    final site =
        WeiboSite.values.where((s) => s.name == meta['site']).firstOrNull;
    final owner = meta['ownerUid'];
    final scope = meta['scopeKey'];
    if ((meta['site'] != null && site == null) ||
        (owner != null && owner is! String) ||
        (scope != null && scope is! String)) {
      return null;
    }
    return FeedCursor(Map<String, String>.unmodifiable(fields),
        site: site, ownerUid: owner, scopeKey: scope);
  }

  static Map<String, String>? _metadata(FeedCursor? cursor) {
    final meta = {
      if (cursor?.site case final site?) 'site': site.name,
      if (cursor?.ownerUid case final uid?) 'ownerUid': uid,
      if (cursor?.scopeKey case final scope?) 'scopeKey': scope,
    };
    return meta.isEmpty ? null : meta;
  }

  Map<String, dynamic> snapshot() {
    final gapMeta = {
      for (final entry in gaps.entries)
        if (_metadata(entry.value) case final meta?) entry.key: meta,
    };
    return {
      'posts': posts.map(postToSnapshot).toList(),
      'older': older?.parameters,
      if (_metadata(older) case final meta?) 'olderMeta': meta,
      'gaps': gaps.map((id, cursor) => MapEntry(id, cursor?.parameters)),
      if (gapMeta.isNotEmpty) 'gapMeta': gapMeta,
      'anchor': anchor,
    };
  }

  String? get chronologicalHeadId =>
      posts.where((post) => post.pinned != true).firstOrNull?.id ??
      posts.firstOrNull?.id;

  void refresh(FeedPage page) {
    if (posts.isEmpty) {
      posts = List.of(page.posts);
      older = page.next;
    } else if (page.posts.isNotEmpty) {
      _splice(0, page, chronologicalHeadId ?? posts.first.id);
    } else if (page.filteredAds > 0 && page.next != null) {
      gaps[chronologicalHeadId ?? posts.first.id] = page.next;
    }
    _trim();
  }

  void append(FeedPage page) {
    final ids = posts.map((post) => post.id).toSet();
    posts.addAll(page.posts.where((post) => ids.add(post.id)));
    older = page.next;
    _trim();
  }

  void fill(String beforeId, FeedPage page) {
    final index = posts.indexWhere((post) => post.id == beforeId);
    if (index < 0 || !gaps.containsKey(beforeId)) return;
    _splice(index, page, beforeId);
    _trim();
  }

  bool remove(String id) {
    final index = posts.indexWhere((post) => post.id == id);
    if (index < 0) return false;
    posts.removeAt(index);
    if (gaps.containsKey(id)) {
      final gap = gaps.remove(id);
      if (index < posts.length) {
        final nextId = posts[index].id;
        // The upper cursor resumes immediately below the surviving predecessor.
        if (gap != null || !gaps.containsKey(nextId)) gaps[nextId] = gap;
      } else if (gap != null) {
        older = gap;
      }
    }
    if (anchor == id) anchor = null;
    return true;
  }

  void _splice(int index, FeedPage page, String boundary) {
    final known = posts.skip(index).toList();
    final returned = {for (final post in page.posts) post.id: post};
    final checkChronological =
        index == 0 && known.any((post) => post.pinned != true);
    final overlap = known.indexWhere((post) =>
        (!checkChronological || post.pinned != true) &&
        returned.containsKey(post.id));
    // Keep every cached post. Seeing overlap proves adjacency only as far
    // as the first shared chronological entry; older recorded gaps keep their own cursors.
    if (overlap >= 0) {
      gaps.remove(boundary);
      for (var i = 1; i < known.length; i++) {
        if ((!checkChronological || known[i - 1].pinned != true) &&
            returned.containsKey(known[i - 1].id) &&
            returned.containsKey(known[i].id)) {
          gaps.remove(known[i].id);
        }
      }
    } else {
      gaps[boundary] = page.next;
    }
    final prefix = posts.take(index).toList();
    final ids = prefix.map((post) => post.id).toSet();
    final oldIndexes = {
      for (var i = 0; i < known.length; i++) known[i].id: i,
    };
    var oldIndex = 0;
    void add(WeiboPost post) {
      if (ids.add(post.id)) prefix.add(post);
    }

    for (final post in page.posts) {
      final match = oldIndexes[post.id];
      if (match != null) {
        while (oldIndex <= match) {
          final cached = known[oldIndex++];
          add(returned[cached.id] ?? cached);
        }
      } else {
        add(post);
      }
    }
    for (final cached in known.skip(oldIndex)) {
      add(returned[cached.id] ?? cached);
    }
    posts = prefix;
  }

  void _trim() {
    if (posts.length > maxPosts) {
      // Only a cursor at the cut still follows the last retained post.
      older = gaps[posts[maxPosts].id];
      posts = posts.take(maxPosts).toList();
    }
    final ids = posts.map((post) => post.id).toSet();
    gaps.removeWhere((id, _) => !ids.contains(id));
    if (!ids.contains(anchor)) anchor = null;
  }
}
