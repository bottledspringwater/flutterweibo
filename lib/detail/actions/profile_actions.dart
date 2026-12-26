import '../../feed/feed_data.dart';
import '../../identity/user_identity.dart';
import '../../l10n/copy.dart';
import '../../performance/fast_patterns.dart';
import '../../profile/profile_api.dart';
import '../../session/app_mutation_bus.dart';
import 'action_session.dart';

class UserFollowState {
  const UserFollowState(this.owner, this.profile);
  final String owner;
  final UserProfile profile;
}

typedef BlockedUser = ({
  String name,
  String? avatar,
  String description,
  UserIdentity identity,
});

class ProfileBlockState {
  const ProfileBlockState(
      {required this.owner,
      required this.blocked,
      required this.blockedBy,
      this.message});
  final String owner;
  final bool? blocked, blockedBy;
  final String? message;
}

extension ProfileActions on ActionSession {
  Future<UserFollowState> readFollowState(String target,
      {Future<Map<String, dynamic>> Function(Uri)? readProfile}) async {
    late UserFollowState state;
    await runPostingSession((_, owner, ensureCurrent) async {
      final profile =
          await ProfileApi(getJson: readProfile ?? transport.getJson)
              .fetch(target);
      ensureCurrent();
      if (!isPositiveNumericId(owner)) {
        throw const FeedException(Copy.logInToContinue, needsSession: true);
      }
      state = UserFollowState(owner, profile);
    });
    return state;
  }

  Future<UserFollowState> setFollowing(String target, bool following,
      {required String expectedUid, required bool expectedFollowing}) async {
    if (!isPositiveNumericId(target)) {
      throw const FeedException(Copy.invalidUserId);
    }
    late UserFollowState state;
    await runPostingSession((token, owner, ensureCurrent) async {
      if (owner == target) {
        throw const FeedException(Copy.cannotFollowYourself);
      }
      final profiles = ProfileApi(getJson: transport.getJson);
      final before = await profiles.fetch(target);
      ensureCurrent();
      if (before.isFollowing == null) {
        throw const FeedException(Copy.followStateUnavailable);
      }
      if (before.isFollowing != expectedFollowing ||
          following == expectedFollowing) {
        throw const FeedException(Copy.followStateChanged);
      }
      // Official mobile Follow button sends its CURRENT sub_type to both
      // create and destory (the latter spelling is the website endpoint).
      await submit(
          following ? '/api/friendships/create' : '/api/friendships/destory',
          {'uid': target, 'sub_type': expectedFollowing ? '1' : '0'},
          token,
          ensureCurrent);
      final after = await profiles.fetch(target);
      ensureCurrent(submitted: true);
      if (after.isFollowing != following) {
        throw const FeedException(Copy.followResultUnconfirmed);
      }
      state = UserFollowState(owner, after);
    }, expectedUid: expectedUid);
    AppMutationBus.instance
        .markDirty(AppMutationDomain.followGroups, ownerUid: state.owner);
    if (!following) {
      AppMutationBus.instance
          .markDirty(AppMutationDomain.subscriptions, ownerUid: state.owner);
    }
    return state;
  }

  Future<({String owner, void Function() check})> _blockSession(
      {String? expectedOwner}) async {
    final readDesktop = transport.desktopGetJson;
    if (readDesktop == null)
      throw const FeedException(Copy.weiboBlockUnavailable);
    final mobileBefore = transport.generation?.call();
    final desktopBefore = transport.desktopGeneration?.call();
    void check() {
      if (mobileBefore != transport.generation?.call() ||
          desktopBefore != transport.desktopGeneration?.call()) {
        throw const FeedException(Copy.yourLoginHasChangedRefreshToCheck);
      }
    }

    final mobile =
        await transport.getJson(Uri.https('m.weibo.cn', '/api/config'));
    requireSuccess(mobile);
    check();
    final account = asMap(mobile['data']);
    final owner = '${account['uid'] ?? ''}';
    if (weiboFlag(account['login']) != true || !isPositiveNumericId(owner)) {
      throw const FeedException(Copy.logInToContinue, needsSession: true);
    }
    if (expectedOwner != null && owner != expectedOwner) {
      throw const FeedException(Copy.yourLoginHasChangedTryAgain);
    }
    final desktop = await readDesktop(
        Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'}));
    check();
    if (weiboFlag(desktop['ok']) != true || '${desktop['data']}' != owner) {
      throw const FeedException(Copy.weiboBlockNeedsMatchingDesktopLogin,
          needsSession: true);
    }
    return (owner: owner, check: check);
  }

  Future<ProfileBlockState> readBlockState(String uid,
      {Future<Map<String, dynamic>> Function(Uri)? readProfile}) async {
    if (!isPositiveNumericId(uid))
      throw const FeedException(Copy.invalidUserId);
    final session = await _blockSession();
    session.check();
    final json = await (readProfile ?? transport.desktopGetJson!)(
        Uri.https('weibo.com', '/ajax/profile/info', {'uid': uid}));
    session.check();
    requireSuccess(json);
    final data = asMap(json['data']);
    final user = asMap(data['user']);
    if ('${user['idstr'] ?? user['id'] ?? ''}' != uid) {
      throw const FeedException(Copy.theReturnedProfileDoesNotMatchThis);
    }
    final message = data['blockText'];
    return ProfileBlockState(
        owner: session.owner,
        blocked: weiboFlag(data['block']),
        blockedBy: weiboFlag(data['block_me']),
        message: message is String && message.trim().isNotEmpty
            ? plainText(message)
            : null);
  }

  Future<({String owner, List<BlockedUser> users, bool more})> blockedUsers(
      int page,
      {String? expectedOwner}) async {
    if (page < 1) throw const FeedException(Copy.unableToLoadUsers);
    final session = await _blockSession(expectedOwner: expectedOwner);
    session.check();
    final json = await transport.desktopGetJson!(Uri.https(
        'weibo.com', '/ajax/setting/getFilteredUsers', {'page': '$page'}));
    session.check();
    requireSuccess(json);
    final rows = json['card_group'];
    if (rows is! List) throw const FeedException(Copy.unableToLoadUsers);
    final users = <String, BlockedUser>{};
    for (final raw in rows) {
      final row = asMap(raw);
      final name = row['title_sub'];
      if (name is! String || plainText(name).trim().isEmpty) {
        throw const FeedException(Copy.unableToLoadUsers);
      }
      final cleanName = plainText(name).trim();
      final embedded = asMap(row['user']);
      users[cleanName] = (
        name: cleanName,
        avatar: imageUrl(row['pic']),
        description: plainText('${row['desc1'] ?? ''}'),
        identity: UserIdentity.fromJson(embedded.isEmpty ? row : embedded),
      );
    }
    final next = json['next_cursor'];
    if (next != null && next is! String && next is! int) {
      throw const FeedException(Copy.unableToLoadUsers);
    }
    return (
      owner: session.owner,
      users: users.values.toList(),
      more: rows.isNotEmpty &&
          next != null &&
          '$next'.isNotEmpty &&
          '$next' != '0'
    );
  }

  Future<void> blockUser(String uid, {String? expectedOwner}) =>
      _changeBlock(uid: uid, block: true, expectedOwner: expectedOwner);

  Future<void> unblockUser(
          {String? uid, String? screenName, required String expectedOwner}) =>
      _changeBlock(
          uid: uid,
          screenName: screenName,
          block: false,
          expectedOwner: expectedOwner);

  Future<void> _changeBlock(
      {String? uid,
      String? screenName,
      required bool block,
      String? expectedOwner}) async {
    final writeDesktop = transport.desktopPostForm;
    if (!transport.canBlock ||
        writeDesktop == null ||
        (uid != null
            ? !isPositiveNumericId(uid)
            : screenName == null || screenName.trim().isEmpty)) {
      throw const FeedException(Copy.weiboBlockUnavailable);
    }
    if (sending)
      throw const FeedException(Copy.pleaseWaitForThePreviousActionTo);
    sending = true;
    try {
      final session = await _blockSession(expectedOwner: expectedOwner);
      if (session.owner == uid)
        throw const FeedException(Copy.cannotBlockYourOwnAccount);
      final path = block
          ? '/ajax/statuses/filterUser'
          : uid != null
              ? '/ajax/statuses/deleteFilters'
              : '/ajax/setting/deleteFilteredUser';
      final fields = <String, String>{
        if (uid != null) 'uid': uid else 'screen_name': screenName!,
        if (block) ...{'status': '1', 'interact': '1', 'follow': '1'},
      };
      session.check();
      final result = await writeDesktop(Uri.https('weibo.com', path), fields);
      session.check();
      requireSuccess(result);
    } finally {
      sending = false;
    }
  }
}
