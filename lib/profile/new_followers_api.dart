import '../feed/feed_data.dart';
import '../identity/user_identity.dart';
import '../l10n/copy.dart';
import '../performance/fast_patterns.dart';

typedef NewFollower = ({
  String id,
  String name,
  String? avatar,
  String description,
  String source,
  UserIdentity identity,
});

extension NewFollowerIdentity on NewFollower {
  NewFollower withIdentity(UserIdentity identity) => (
        id: id,
        name: name,
        avatar: avatar,
        description: description,
        source: source,
        identity: identity,
      );
}

class NewFollowersResult {
  const NewFollowersResult(
      {required this.users,
      required this.hasMore,
      this.tips = '',
      this.requestedUnreadCount});
  final List<NewFollower> users;
  final bool hasMore;
  final String tips;
  final int? requestedUnreadCount;

  List<String> get followerIds => users.map((user) => user.id).toList();
}

/// Matches FansDetail in the official desktop bundle: new_follows is its own
/// section of the friendships response, distinct from the general users list.
class NewFollowersApi {
  const NewFollowersApi(
      {required this.uid,
      required this.getJson,
      this.newFollowerCount = 0,
      this.readUnreadCount});
  final String uid;
  final int newFollowerCount;
  final int? Function()? readUnreadCount;
  final Future<Map<String, dynamic>> Function(Uri) getJson;

  Future<NewFollowersResult> fetch(int page,
      {int? firstPageUnreadCount}) async {
    final requestedCount = firstPageUnreadCount ??
        (readUnreadCount == null ? newFollowerCount : readUnreadCount!());
    final count = requestedCount ?? 0;
    if (!isPositiveNumericId(uid) || page < 1 || count < 0) {
      throw const FeedException(Copy.unableToLoadNewFollowers);
    }
    final account = await getJson(
        Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'}));
    requireSuccess(account);
    final actual = '${account['data'] ?? ''}';
    if (!isPositiveNumericId(actual)) {
      throw const FeedException(Copy.yourWebSessionHasExpiredPleaseLog,
          needsSession: true);
    }
    if (actual != uid) {
      throw const FeedException(Copy.theWebSessionsBelongToDifferentAccounts,
          needsSession: true);
    }
    final json =
        await getJson(Uri.https('weibo.com', '/ajax/friendships/friends', {
      'uid': uid,
      'type': 'new_follows',
      'relate': 'fans',
      'page': '$page',
      'count': '20',
      'newFollowerCount': '$count',
    }));
    requireSuccess(json);
    final section = asMap(json['new_follows']);
    // FansDetail treats an absent/empty section as the end of this list.
    if (section.isEmpty)
      return NewFollowersResult(
          users: const [],
          hasMore: false,
          requestedUnreadCount: requestedCount);
    final rows = section['list'];
    if (rows is! List) throw const FeedException(Copy.unableToLoadNewFollowers);
    final users = <String, NewFollower>{};
    for (final raw in rows) {
      final user = asMap(raw);
      final id = '${user['idstr'] ?? user['id'] ?? ''}';
      final name = user['screen_name'];
      if (!isPositiveNumericId(id) ||
          name is! String ||
          plainText(name).trim().isEmpty) continue;
      final identity = UserIdentity.fromJson(user);
      users.update(
          id,
          (previous) =>
              previous.withIdentity(identity.supplementFrom(previous.identity)),
          ifAbsent: () => (
                id: id,
                name: plainText(name),
                avatar: imageUrl(user['avatar_hd']) ??
                    imageUrl(user['profile_image_url']),
                description: plainText(
                    '${user['verified_reason'] ?? user['description'] ?? ''}'),
                source: plainText(
                    '${asMap(user['origin_source_info'])['text'] ?? ''}'),
                identity: identity,
              ));
    }
    if (rows.isNotEmpty && users.isEmpty)
      throw const FeedException(Copy.unableToReadUserDetails);
    return NewFollowersResult(
        users: users.values.toList(),
        hasMore: rows.isNotEmpty,
        requestedUnreadCount: requestedCount,
        tips: plainText('${section['tips'] ?? ''}'));
  }
}
