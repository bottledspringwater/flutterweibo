import '../l10n/copy.dart';
import 'feed_data.dart';

class WeiboApi {
  WeiboApi({required this.getJson});

  final Future<Map<String, dynamic>> Function(Uri uri) getJson;
  Future<List<Map<String, dynamic>>>? _channels;

  void clearChannels() => _channels = null;

  Future<List<Map<String, dynamic>>> _loadChannels() async {
    final json = await getJson(Uri.https('m.weibo.cn', '/api/config/list'));
    requireSuccess(json);
    final channels = asMap(json['data'])['channel'];
    if (channels is! List)
      throw const FeedException(Copy.unableToLoadChannelsCheckYourLogin);
    return channels.map(asMap).toList();
  }

  Future<FeedPage> fetchFeed(FeedKind kind, [FeedCursor? cursor]) async {
    if (kind == FeedKind.following) {
      final json = await getJson(Uri.https('m.weibo.cn', '/feed/friends', {
        if (cursor?.parameters['max_id'] case final max?) 'max_id': max,
      }));
      final page = FeedPage.fromJson(json, followingFeed: true);
      final max = '${asMap(json['data'])['max_id'] ?? ''}';
      return FeedPage(
          posts: page.posts,
          filteredAds: page.filteredAds,
          next: (page.posts.isNotEmpty || page.filteredAds > 0) &&
                  max.isNotEmpty &&
                  max != '0'
              ? FeedCursor(Map.unmodifiable({'max_id': max}))
              : null);
    }
    List<Map<String, dynamic>> channels;
    try {
      channels = await (_channels ??= _loadChannels());
    } catch (_) {
      _channels = null;
      rethrow;
    }
    final candidates = channels.where((channel) => kind == FeedKind.recommended
        ? channel['name'] == '热门'
        : channel['name'] == '榜单');
    if (candidates.isEmpty)
      throw const FeedException(Copy.thisChannelIsCurrentlyUnavailable);
    final channel = candidates.first;
    final gid = '${channel['gid'] ?? ''}';
    if (gid.isEmpty)
      throw const FeedException(Copy.thisChannelIsMissingTheInformationNeeded);
    final isTrend = channel['type'] == 'trend';
    final uri = Uri.https('m.weibo.cn',
        isTrend ? '/api/feed/trendtop' : '/api/container/getIndex', {
      'containerid': gid,
      if (!isTrend) 'openApp': '0',
      ...?cursor?.parameters,
    });
    return FeedPage.fromJson(await getJson(uri));
  }
}
