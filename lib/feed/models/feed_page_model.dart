import '../../l10n/ui_text.dart';

import 'feed_types_and_errors.dart';
import 'post_feed_context.dart';
import 'weibo_post_model.dart';
import 'weibo_primitives_and_text.dart';

class FeedPage {
  const FeedPage({required this.posts, this.next, this.filteredAds = 0});

  final List<WeiboPost> posts;
  final int filteredAds;
  final FeedCursor? next;

  factory FeedPage.fromJson(Map<String, dynamic> json,
      {bool followingFeed = false, String? viewerUid}) {
    requireSuccess(json);
    final data = asMap(json['data']);
    if (data['cards'] is! List &&
        data['statuses'] is! List &&
        data['trends'] is! List) {
      throw const FeedException(Copy.unableToFindPostsInTheResponse);
    }
    final posts = <String, WeiboPost>{};
    var filteredAds = 0;
    Object? firstParseError;
    void collect(Object? value) {
      if (value is List) {
        for (final item in value) {
          collect(item);
        }
      } else if (value is Map) {
        final item = asMap(value);
        if (isWeiboCommercialAd(item)) {
          filteredAds++;
          return;
        }
        final mblog = asMap(item['mblog']);
        if (mblog.isNotEmpty) {
          collect(item['title'] != null && mblog['title'] == null
              ? <String, dynamic>{'title': item['title'], ...mblog}
              : mblog);
        } else if ((item['id'] != null || item['idstr'] != null) &&
            (item['text'] != null || item['text_raw'] != null)) {
          try {
            final post = WeiboPost.fromJson(item,
                followingFeed: followingFeed, viewerUid: viewerUid);
            if (post.id.isNotEmpty) posts.putIfAbsent(post.id, () => post);
          } catch (error) {
            if (error is FeedException) rethrow;
            firstParseError ??= error;
          }
        } else {
          collect(item['card_group']);
          collect(item['feeds']);
        }
      }
    }

    collect(data['trends']);
    collect(data['cards'] ?? data['statuses']);
    if (posts.isEmpty && firstParseError != null) {
      throw firstParseError!;
    }
    final info = asMap(data['cardlistInfo']);
    final since = '${info['since_id'] ?? ''}';
    final page = integer(data['page'] ?? info['page']);
    final max = '${data['max_id'] ?? ''}';
    FeedCursor? next;
    if (posts.isNotEmpty || filteredAds > 0) {
      if (since.isNotEmpty && since != '0') {
        next = FeedCursor(Map.unmodifiable({'since_id': since}));
      } else if (page != null && page > 0) {
        next = FeedCursor(Map.unmodifiable({'page': '$page'}));
      } else if (max.isNotEmpty && max != '0') {
        next = FeedCursor(Map.unmodifiable({'max_id': max}));
      }
    }
    return FeedPage(
        posts: List.unmodifiable(posts.values),
        next: next,
        filteredAds: filteredAds);
  }
}
