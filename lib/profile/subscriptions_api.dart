import '../feed/feed_data.dart';
import '../feed/home_boards.dart';
import '../identity/user_identity.dart';
import '../l10n/copy.dart';
import 'profile_sections.dart';

typedef SubscriptionUser = ({
  String id,
  String name,
  String? avatar,
  bool? special,
  UserIdentity identity,
});

class SubscriptionsApi {
  SubscriptionsApi({
    required this.uid,
    required this.getJson,
    required this.post,
  });

  final String uid;
  final Future<Map<String, dynamic>> Function(Uri) getJson;
  final Future<Map<String, dynamic>> Function(Uri, Map<String, String>) post;
  final _specialStatusCache = <String, ({bool special, DateTime expiresAt})>{};
  static const _specialCacheTtl = Duration(minutes: 5);

  Future<void> _verifyAccount() async {
    final json = await getJson(
        Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'}));
    requireSuccess(json);
    final actual = '${json['data'] ?? ''}';
    if (!RegExp(r'^[1-9]\d*$').hasMatch(actual)) {
      throw const FeedException(Copy.yourWebSessionHasExpiredPleaseLog,
          needsSession: true);
    }
    if (actual != uid) {
      throw const FeedException(Copy.theWebSessionsBelongToDifferentAccounts,
          needsSession: true);
    }
  }

  Future<({List<SubscriptionUser> users, String? cursor})> following(
      int page, String? cursor) async {
    await _verifyAccount();
    final json = await getJson(Uri.https(
      'weibo.com',
      '/ajax/profile/followContent',
      {
        'sortType': '',
        if (cursor != null) 'page': '$page',
        if (cursor != null) 'next_cursor': cursor,
      },
    ));
    requireSuccess(json);
    await _verifyAccount();
    final data = asMap(json['data']);
    final follows = asMap(data['follows']);
    final rows = follows['users'];
    if (rows is! List) throw const FeedException(Copy.unableToLoadUsers);

    final featured = asMap(data['specialAttention'])['users'];
    final users = <String, SubscriptionUser>{};
    for (final (raw, isFeatured) in [
      for (final row in rows) (row, false),
      if (featured is List)
        for (final row in featured) (row, true),
    ]) {
      final row = asMap(raw);
      final embedded = asMap(row['user']);
      final user = embedded.isEmpty ? row : embedded;
      final id = '${user['idstr'] ?? user['id'] ?? ''}';
      final name = plainText('${user['screen_name'] ?? ''}');
      if (!RegExp(r'^[1-9]\d*$').hasMatch(id) || name.isEmpty || id == uid) {
        continue;
      }
      final identity = UserIdentity.fromJson(user);
      final previous = users[id];
      users[id] = (
        id: id,
        name: name,
        avatar: imageUrl(user['avatar_hd']) ??
            imageUrl(user['profile_image_url']) ??
            previous?.avatar,
        special: isFeatured
            ? true
            : weiboFlag(user['special_follow']) ??
                weiboFlag(row['special_follow']),
        identity: identity.supplementFrom(previous?.identity),
      );
    }
    if (rows.isNotEmpty && users.isEmpty) {
      throw const FeedException(Copy.unableToReadUserDetails);
    }
    final next =
        '${follows['next_cursor_str'] ?? follows['next_cursor'] ?? ''}';
    return (
      users: users.values.toList(),
      cursor: next.isEmpty || next == '0' || next == cursor ? null : next,
    );
  }

  Future<bool> specialStatus(String target) async {
    await _verifyAccount();
    final special = await _readSpecialStatus(target);
    await _verifyAccount();
    return special;
  }

  Future<bool> _readSpecialStatus(String target, {bool allowCache = false}) async {
    if (allowCache) {
      final cached = _specialStatusCache[target];
      if (cached != null && DateTime.now().isBefore(cached.expiresAt)) {
        return cached.special;
      }
    }
    final json = await getJson(
        Uri.https('weibo.com', '/ajax/profile/info', {'uid': target}));
    requireSuccess(json);
    final user = asMap(asMap(json['data'])['user']);
    final special = weiboFlag(user['special_follow']);
    if ('${user['idstr'] ?? user['id']}' != target || special == null) {
      throw const FeedException(Copy.unableToReadUserDetails);
    }
    _specialStatusCache[target] = (
      special: special,
      expiresAt: DateTime.now().add(_specialCacheTtl),
    );
    return special;
  }

  Future<void> setSpecial(String target, bool enabled) async {
    if (!RegExp(r'^[1-9]\d*$').hasMatch(target) || target == uid) {
      throw const FeedException(Copy.unableToReadUserDetails);
    }
    await _verifyAccount();
    final result = await post(
      Uri.https(
          'weibo.com',
          enabled
              ? '/ajax/friendships/specialAdd'
              : '/ajax/friendships/specialDestory'),
      {'touid': target},
    );
    requireSuccess(result);
    if (weiboFlag(result['result']) != true) {
      throw const FeedException(Copy.actionFailedCheckYourLoginOrComplete);
    }
    _specialStatusCache[target] = (
      special: enabled,
      expiresAt: DateTime.now().add(_specialCacheTtl),
    );
  }

  /// Reads the author's existing web profile feed; never changes follow state.
  Future<FeedPage> authorPosts(String target, FeedCursor? cursor) async {
    await _verifyAccount();
    final result = await ProfileSectionsApi(getJson: getJson).fetch(
      target,
      const ProfileSection(id: 'feed', label: '', desktopName: 'feed'),
      cursor: cursor,
    );
    await _verifyAccount();
    // Profile responses can include cards authored by unrelated users. Only
    // the outer author belongs to this source; keep their embedded repost.
    // Preserve the upstream cursor even if this whole page is filtered out.
    return FeedPage(
        posts: result.posts.where((post) => post.authorUid == target).toList(),
        next: result.next);
  }

  /// Resolves the signed-in account's existing Special Follow group dynamically.
  Future<FeedPage> specialPosts(FeedCursor? cursor) async {
    if (cursor == null) _specialStatusCache.clear();
    await _verifyAccount();
    final result =
        await HomeBoardsApi(getJson).fetch(homeBoards[4]!, cursor, uid: uid);
    // A group response alone is not proof of current Special Follow membership.
    // Confirm each outer author's current relationship before exposing any row.
    // Reuse verified results across pagination rounds within a short TTL;
    // fresh cursor==null refreshes always revalidate live from the server.
    final authors = result.posts
        .map((post) => post.authorUid)
        .whereType<String>()
        .where((id) => RegExp(r'^[1-9]\d*$').hasMatch(id))
        .toSet()
        .toList();
    final allowed = <String>{};
    var index = 0, failures = 0;
    Object? firstFailure;
    StackTrace? firstStack;
    Object? fatal;
    StackTrace? fatalStack;
    Future<void> worker() async {
      while (index < authors.length && fatal == null) {
        final author = authors[index++];
        try {
          if (await _readSpecialStatus(author, allowCache: cursor != null)) {
            allowed.add(author);
          }
        } catch (error, stack) {
          // Session / rate-limit failures apply to every author: abort.
          if (error is FeedException &&
              (error.needsSession || error.rateLimited)) {
            fatal ??= error;
            fatalStack ??= stack;
            return;
          }
          // Otherwise fail closed for this author only (row stays hidden) so
          // one unreadable profile does not drop the whole page.
          failures++;
          firstFailure ??= error;
          firstStack ??= stack;
        }
      }
    }

    await Future.wait(
        [for (var i = 0; i < authors.length && i < 2; i++) worker()]);
    if (fatal != null) Error.throwWithStackTrace(fatal!, fatalStack!);
    if (authors.isNotEmpty && failures == authors.length) {
      Error.throwWithStackTrace(firstFailure!, firstStack!);
    }
    await _verifyAccount();
    return FeedPage(
        posts: result.posts
            .where((post) => allowed.contains(post.authorUid))
            .toList(),
        next: result.next);
  }
}
