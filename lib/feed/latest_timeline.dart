import 'feed_data.dart';
import 'post_snapshot.dart';
import '../reading/reading_store.dart';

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
    posts = (decodedPosts ?? ReadingStore.decodePosts(data['posts']))
        .take(maxPosts)
        .toList();
    final ids = posts.map((post) => post.id).toSet();
    final savedAnchor = data['anchor'];
    anchor = ids.contains(savedAnchor) ? savedAnchor as String : null;
    older = _cursor(data['older']);
    gaps.clear();
    for (final MapEntry(:key, :value) in asMap(data['gaps']).entries) {
      if (ids.contains(key)) gaps[key] = _cursor(value);
    }
  }

  static FeedCursor? _cursor(Object? raw) {
    final fields = asMap(raw);
    if (fields.isEmpty || fields.values.any((value) => value is! String)) {
      return null;
    }
    return FeedCursor(Map<String, String>.from(fields));
  }

  Map<String, dynamic> snapshot() => {
        'posts': posts.map(postToSnapshot).toList(),
        'older': older?.parameters,
        'gaps': gaps.map((id, cursor) => MapEntry(id, cursor?.parameters)),
        'anchor': anchor,
      };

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
        if (!gaps.containsKey(nextId)) gaps[nextId] = gap;
      } else if (gap != null && older == null) {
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
      // Truncated older posts can be recovered by refreshing the timeline.
      posts = posts.take(maxPosts).toList();
      older = null;
    }
    final ids = posts.map((post) => post.id).toSet();
    gaps.removeWhere((id, _) => !ids.contains(id));
    if (!ids.contains(anchor)) anchor = null;
  }
}
