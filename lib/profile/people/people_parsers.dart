import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/identity/user_identity.dart';
import 'package:flutterweibo/l10n/ui_text.dart';
import 'package:flutterweibo/performance/fast_patterns.dart';
import 'package:flutterweibo/profile/people/people_models.dart';
import 'package:flutterweibo/profile/profile_api.dart';

({
  Map<String, ProfilePerson> users,
  int nextPage,
  int? nextCursor,
}) parsePeopleListResponse(
  Map<String, dynamic> json, {
  required int page,
  required bool refresh,
  required Map<String, ProfilePerson> existing,
}) {
  requireSuccess(json);
  final rows = json['users'];
  if (rows is! List) throw const FeedException(Copy.unableToLoadUsers);
  final users = <String, ProfilePerson>{};
  for (final raw in rows) {
    final user = asMap(raw);
    final uid = '${user['idstr'] ?? user['id'] ?? ''}';
    final name = user['screen_name'];
    if (isPositiveNumericId(uid) && name is String) {
      users[uid] = (
        name: plainText(name),
        avatar: imageUrl(user['avatar_hd']) ??
            imageUrl(user['profile_image_url']),
        identity: UserIdentity.fromJson(user).supplementFrom(
          users[uid]?.identity ?? (refresh ? null : existing[uid]?.identity),
        ),
      );
    }
  }
  if (rows.isNotEmpty && users.isEmpty) {
    throw const FeedException(Copy.unableToReadUserDetails);
  }
  return (
    users: users,
    nextPage: integer(json['next_page']) ?? page + 1,
    nextCursor: integer(json['next_cursor']),
  );
}

ProfileRelationGroup? mergeDetailAndMobileKnownFollowers(
  ProfileRelationGroup? detailKnown,
  ProfileRelationGroup? mobileKnown,
) {
  if (detailKnown != null && mobileKnown != null) {
    if (detailKnown.isEmpty) return mobileKnown;
    if (mobileKnown.isEmpty && mobileKnown.moreContainerId == null) {
      return detailKnown;
    }
    return ProfileApi.mergeRelationGroups(detailKnown, mobileKnown);
  }
  return detailKnown ?? mobileKnown;
}
