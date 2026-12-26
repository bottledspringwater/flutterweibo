import '../performance/fast_patterns.dart';
import '../l10n/copy.dart';
import 'feed_data.dart';

/// Desktop's normal following feed and chronological following feed are distinct.
/// Both use cookies scoped to weibo.com, never the mobile site's Cookie header.
class DesktopFeedApi {
  DesktopFeedApi({required this.getJson});
  final Future<Map<String, dynamic>> Function(Uri uri) getJson;

  Future<FeedPage> fetchFeed({required bool latest, FeedCursor? cursor}) async {
    String? listId;
    if (!latest) {
      listId = cursor?.parameters['list_id'];
      if (listId == null) {
        final identity = await getJson(
            Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'}));
        requireSuccess(identity);
        final uid = '${identity['data'] ?? ''}';
        if (!isPositiveNumericId(uid)) {
          throw const FeedException(Copy.logInToViewYourFollowingFeed,
              needsSession: true);
        }
        listId = '10001$uid';
      }
    }
    final json = await getJson(Uri.https(
        'weibo.com',
        latest
            ? '/ajax/feed/friendstimeline'
            : '/ajax/feed/unreadfriendstimeline',
        {
          'count': '20',
          'max_id': cursor?.parameters['max_id'] ?? '0',
          if (!latest) ...{
            'list_id': listId!,
            'refresh': '4',
            if (cursor == null) 'since_id': '0',
          },
        }));
    requireSuccess(json);
    final data = json['data'] is Map ? asMap(json['data']) : json;
    if (data['statuses'] is! List) {
      throw const FeedException(Copy.unableToLoadYourFollowingFeedCheck);
    }
    final page = FeedPage.fromJson({'ok': 1, 'data': data});
    // Preserve the server's string form, which can exceed JSON number precision.
    final max = '${data['max_id_str'] ?? data['max_id'] ?? ''}';
    final hasMore = page.posts.isNotEmpty &&
        max.isNotEmpty &&
        max != '0' &&
        '${data['max_id']}' != '0' &&
        max != cursor?.parameters['max_id'];
    return FeedPage(
        posts: page.posts,
        next: hasMore
            ? FeedCursor(Map.unmodifiable(
                {'max_id': max, if (listId != null) 'list_id': listId}))
            : null);
  }
}
