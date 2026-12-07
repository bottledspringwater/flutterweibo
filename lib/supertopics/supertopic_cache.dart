import '../feed/feed_data.dart';
import '../feed/post_snapshot.dart';
import '../reading/reading_store.dart';
import 'supertopic_api.dart';

/// Account-isolated, quota-managed reading copies; never persist action tokens.
class SuperTopicCache {
  const SuperTopicCache(this.store);
  final ReadingStore store;
  Map<String, dynamic> _topic(SuperTopicSummary t) => {
        'id': t.id,
        'name': t.name,
        'avatar': t.avatar,
        'description': t.description,
        'stats': t.stats
      };
  SuperTopicSummary _summary(Map<String, dynamic> t) => SuperTopicSummary(
      id: t['id'] as String,
      name: t['name'] as String,
      avatar: t['avatar'] as String?,
      description: t['description'] as String? ?? '',
      stats: (t['stats'] as List? ?? []).whereType<String>().toList());
  Map<String, dynamic> _channel(SuperTopicChannel c) =>
      {'name': c.name, 'id': c.containerId, 'default': c.isDefault};
  List<SuperTopicChannel> _channels(Object? rows) => (rows as List? ?? [])
      .map(asMap)
      .map((c) => SuperTopicChannel(
          name: c['name'] as String,
          containerId: c['id'] as String,
          isDefault: c['default'] == true))
      .toList();
  Future<SuperTopicPage?> load(String uid, String containerId) async {
    try {
      final data =
          await store.loadFeatureSnapshot(uid, 'supertopic:page:$containerId');
      if (data.isEmpty || asMap(data['topic'])['id'] != containerId)
        return null;
      final images = (data['images'] as List? ?? [])
          .map(asMap)
          .map((i) => PostImage(
              thumbnailUrl: i['thumbnail'] as String,
              fullUrl: i['full'] as String))
          .toList();
      return SuperTopicPage(
          topic: _summary(asMap(data['topic'])),
          feed: FeedPage(posts: ReadingStore.decodePosts(data['posts'])),
          channels: _channels(data['channels']),
          filters: _channels(data['filters']),
          notice: data['notice'] as String?,
          rules: data['rules'] as String?,
          mediaImages: images);
    } catch (_) {
      return null;
    }
  }

  Future<void> save(String uid, String containerId, SuperTopicPage page) =>
      store.saveFeatureSnapshot(uid, 'supertopic:page:$containerId', {
        'topic': _topic(page.topic),
        'posts': [for (final p in page.feed.posts) postToSnapshot(p)],
        'channels': page.channels.map(_channel).toList(),
        'filters': page.filters.map(_channel).toList(),
        'notice': page.notice,
        'rules': page.rules,
        'images': [
          for (final i in page.mediaImages)
            {'thumbnail': i.thumbnailUrl, 'full': i.fullUrl}
        ],
      });
  Future<SuperTopicListPage?> loadList(String uid, String key) async {
    try {
      final data = await store.loadFeatureSnapshot(uid, 'supertopic:list:$key');
      if (data['topics'] is! List) return null;
      return SuperTopicListPage(
          topics: (data['topics'] as List).map(asMap).map(_summary).toList());
    } catch (_) {
      return null;
    }
  }

  Future<void> saveList(String uid, String key, SuperTopicListPage page) =>
      store.saveFeatureSnapshot(uid, 'supertopic:list:$key',
          {'topics': page.topics.map(_topic).toList()});
}
