import '../performance/fast_patterns.dart';
import '../l10n/copy.dart';
import '../session/weibo_site.dart';
import 'feed_data.dart';

/// Desktop's normal following feed and chronological following feed are distinct.
/// Both use cookies scoped to weibo.com, never the mobile site's Cookie header.
class DesktopFeedApi {
  DesktopFeedApi({required this.getJson});
  final Future<Map<String, dynamic>> Function(Uri uri) getJson;

  Future<FeedPage> fetchFeed(
      {required bool latest, FeedCursor? cursor, String? uid}) async {
    final scopeKey = latest ? 'desktop:latest' : 'desktop:following';
    if (cursor != null) {
      if (!cursor.matchesScope(expectedSite: WeiboSite.desktop)) {
        throw const FeedException(Copy.unableToLoadYourFollowingFeedCheck);
      }
      if (!cursor.matchesScope(expectedUid: uid)) {
        throw const FeedException(Copy.yourAccountHasChanged,
            needsSession: true, kind: FeedErrorKind.accountChanged);
      }
      if (!cursor.matchesScope(expectedScope: scopeKey)) {
        throw const FeedException(Copy.unableToLoadYourFollowingFeedCheck);
      }
    }
    String? listId;
    if (!latest) {
      listId = cursor?.parameters['list_id'];
      if (uid != null && isPositiveNumericId(uid)) {
        final expectedListId = '10001$uid';
        if (listId != null && listId != expectedListId) {
          throw const FeedException(Copy.yourAccountHasChanged,
              needsSession: true, kind: FeedErrorKind.accountChanged);
        }
        listId = expectedListId;
      } else if (listId == null) {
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
    final viewerUid = !latest &&
            listId != null &&
            listId.startsWith('10001') &&
            listId.length > 5
        ? listId.substring(5)
        : null;
    final page = FeedPage.fromJson({'ok': 1, 'data': data},
        followingFeed: !latest, viewerUid: viewerUid);
    // Preserve the server's string form, which can exceed JSON number precision.
    final max = '${data['max_id_str'] ?? data['max_id'] ?? ''}';
    final hasMore = (page.posts.isNotEmpty || page.filteredAds > 0) &&
        max.isNotEmpty &&
        max != '0' &&
        '${data['max_id']}' != '0' &&
        max != cursor?.parameters['max_id'];
    return FeedPage(
        posts: page.posts,
        filteredAds: page.filteredAds,
        next: hasMore
            ? FeedCursor(
                Map.unmodifiable(
                    {'max_id': max, if (listId != null) 'list_id': listId}),
                site: WeiboSite.desktop,
                ownerUid: viewerUid ??
                    (uid != null && isPositiveNumericId(uid) ? uid : null),
                scopeKey: scopeKey)
            : null);
  }
}
