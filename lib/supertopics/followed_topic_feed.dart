import 'dart:convert';

import '../feed/feed_data.dart';
import '../l10n/copy.dart';
import 'supertopic_api.dart';

typedef _TopicRead = ({
  String id,
  FeedCursor? cursor,
  List<FeedCursor> consumed
});

class FollowedTopicCursor extends FeedCursor {
  FollowedTopicCursor._(this._uid, this._directory, List<_TopicRead> pending,
      Set<String> knownTopics)
      : _pending = List.unmodifiable(pending),
        _knownTopics = Set.unmodifiable(knownTopics),
        super(Map.unmodifiable({
          'followedTopics': jsonEncode([
            _directory?.parameters,
            for (final read in pending) [read.id, read.cursor?.parameters],
          ]),
        }));

  final String _uid;
  final FeedCursor? _directory;
  final List<_TopicRead> _pending;
  final Set<String> _knownTopics;
}

/// Reads the account's followed topics in small batches and interleaves their
/// first pages and continuations. A failed batch can be retried at the same cursor.
class FollowedTopicFeed {
  const FollowedTopicFeed(this.getJson);

  final Future<Map<String, dynamic>> Function(Uri) getJson;

  Future<FeedPage> fetch(String uid, FollowedTopicCursor? cursor) async {
    if (cursor != null && cursor._uid != uid) {
      throw const FeedException(Copy.yourAccountHasChanged, needsSession: true);
    }
    final api = SuperTopicApi(getJson: getJson, expectedUid: () => uid);
    var directory =
        cursor == null ? const FeedCursor({'page': '1'}) : cursor._directory;
    final pending = <_TopicRead>[...?cursor?._pending];
    final knownTopics = <String>{...?cursor?._knownTopics};
    final posts = <String, WeiboPost>{};
    if (directory != null) {
      final page = await api.followed(cursor: directory);
      directory = page.next;
      pending.addAll([
        for (final topic in page.topics)
          if (topic.followed != false && knownTopics.add(topic.id))
            (id: topic.id, cursor: null, consumed: const []),
      ]);
    }
    final batch = pending.take(3).toList();
    final pages = await Future.wait([
      for (final read in batch)
        api.fetch(read.id, cursor: read.cursor, fallbackOnEmptyFeed: true),
    ]);
    pending.removeRange(0, batch.length);
    for (var index = 0; index < batch.length; index++) {
      final read = batch[index];
      final feed = pages[index].feed;
      for (final post in feed.posts) {
        posts.putIfAbsent(post.id, () => post);
      }
      if (feed.next case final next?) {
        if (!read.consumed.any(next.sameAs)) {
          pending.add((
            id: read.id,
            cursor: next,
            consumed: [
              ...read.consumed,
              if (read.cursor case final current?) current,
            ],
          ));
        }
      }
    }

    final next = pending.isEmpty && directory == null
        ? null
        : FollowedTopicCursor._(uid, directory, pending, knownTopics);
    return FeedPage(
      posts: List.unmodifiable(posts.values),
      next: next?.sameAs(cursor) == true ? null : next,
    );
  }
}
