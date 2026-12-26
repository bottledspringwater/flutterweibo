import 'dart:async';

import 'package:flutterweibo/feed/post_snapshot.dart';
import 'package:flutterweibo/identity/user_identity.dart';
import 'package:flutterweibo/profile/subscription_feed.dart';
import 'package:flutterweibo/profile/subscriptions_api.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/search/search_api.dart';

typedef SubscriptionIdentityObservation = ({
  UserIdentity identity,
  UserIdentity? saved,
});

typedef SubscriptionAccountsPageResult = ({
  List<SubscriptionUser> users,
  bool more,
  String? nextCursor,
});

const subscriptionLocalCacheIndex = 'subscriptions:local:v1';

UserIdentity? observedSubscriptionIdentity(
  Map<String, SubscriptionIdentityObservation> latestIdentities,
  String id,
  UserIdentity? saved,
) {
  final observed = latestIdentities[id];
  return identical(observed?.saved, saved) ? observed?.identity : null;
}

({List<SubscriptionUser> users, Map<String, SubscriptionUser> savedById})
    resolveVisibleSubscriptionUsers({
  required String query,
  required List<SubscriptionUser> storeUsers,
  required Map<String, SubscriptionUser> following,
  required Map<String, SubscriptionUser> results,
  required Map<String, SubscriptionIdentityObservation> latestIdentities,
}) {
  final needle = query.toLowerCase();
  bool matches(SubscriptionUser user) =>
      needle.isEmpty ||
      user.name.toLowerCase().contains(needle) ||
      user.id.contains(needle);
  final saved = {for (final user in storeUsers) user.id: user};
  final users = <String, SubscriptionUser>{
    for (final user in saved.values.where(matches)) user.id: user,
    for (final user in following.values.where(matches)) user.id: user,
    for (final user in results.values) user.id: user,
  };
  return (
    users: [
      for (final user in users.values)
        (
          id: user.id,
          name: user.name,
          avatar: user.avatar,
          special: user.special,
          identity:
              observedSubscriptionIdentity(latestIdentities, user.id, saved[user.id]?.identity)
                      ?.supplementFrom(saved[user.id]?.identity) ??
                  saved[user.id]?.identity ??
                  user.identity,
        ),
    ],
    savedById: saved,
  );
}

Future<SubscriptionAccountsPageResult> fetchSubscriptionAccountsPage({
  required SubscriptionsApi api,
  required String query,
  required int page,
  required String? cursor,
}) async {
  if (query.isEmpty) {
    final result = await api.following(page, cursor);
    return (
      users: result.users,
      more: result.cursor != null,
      nextCursor: result.cursor,
    );
  }
  final result = await SearchApi(getJson: api.getJson)
      .search(query, SearchKind.users, page: page);
  return (
    users: [
      for (final u in result.users)
        (
          id: u.uid,
          name: u.name,
          avatar: u.avatar,
          special: null,
          identity: u.identity,
        ),
    ],
    more: result.hasMore,
    nextCursor: null,
  );
}

Future<void> restoreSubscriptionFeedCache({
  required ReadingStore store,
  required String owner,
  required SubscriptionFeedController feed,
  required bool Function() isStillValid,
}) async {
  final generation = store.generation;
  try {
    final snapshots = await Future.wait([
      store.loadSharedSnapshot(owner, subscriptionLocalCacheIndex),
      store.loadTimeline(owner, 'latest'),
    ]);
    if (!isStillValid() || !store.isCurrent(owner, generation)) return;
    feed.seedLocal(
      snapshots.expand((data) => ReadingStore.decodePosts(data['posts'])),
    );
  } catch (_) {
    // An unavailable cache must not block an explicit reload.
  }
}

Future<void> saveSubscriptionFeedCache({
  required ReadingStore? store,
  required String owner,
  required int? generation,
  required List<String> userIds,
  required SubscriptionFeedController feed,
  required bool Function() isCurrent,
}) async {
  if (!isCurrent() ||
      store == null ||
      generation == null ||
      !store.isCurrent(owner, generation)) {
    return;
  }
  final local = userIds.toSet();
  final posts = feed.posts.where((p) => local.contains(p.authorUid)).take(100);
  try {
    await store.saveSharedSnapshot(
      owner,
      subscriptionLocalCacheIndex,
      {'posts': posts.map(postToSnapshot).toList()},
      expectedGeneration: generation,
    );
  } catch (_) {
    // Persistence is optional.
  }
}
