import '../../identity/user_identity.dart';
import '../profile_sections.dart';

class UserProfile {
  const UserProfile(
      {required this.uid,
      required this.name,
      required this.description,
      required this.containerId,
      this.avatar,
      this.covers = const [],
      this.followers,
      this.followersDisplay,
      this.following,
      this.postsCount,
      this.verifiedReason,
      this.ipLocation = '',
      this.identity = const UserIdentity(),
      this.isFollowing,
      this.followMe,
      this.sections = const []});
  final String uid, name, description, ipLocation;
  final UserIdentity identity;
  final String? containerId, avatar, verifiedReason;
  final List<String> covers;
  String? get cover => covers.firstOrNull;
  final int? followers, following, postsCount;
  final String? followersDisplay;
  final bool? isFollowing;
  final bool? followMe;
  final List<ProfileSection> sections;

  bool get isMutualFollow => isFollowing == true && followMe == true;
  bool get followsMeOnly => isFollowing == false && followMe == true;
}

class ProfileRelationUser {
  const ProfileRelationUser({
    required this.uid,
    required this.name,
    this.avatar,
    this.description = '',
    this.identity = const UserIdentity(),
  });

  final String uid;
  final String name;
  final String? avatar;
  final String description;
  final UserIdentity identity;
}

class ProfileRelationGroup {
  const ProfileRelationGroup({
    this.users = const [],
    this.total,
    this.moreContainerId,
    this.hasMore = false,
  });

  final List<ProfileRelationUser> users;
  final int? total;
  final String? moreContainerId;
  final bool hasMore;

  bool get isEmpty => users.isEmpty;
  bool get isNotEmpty => users.isNotEmpty;
}

class ProfileDetailRelation {
  const ProfileDetailRelation({
    this.followedByFollowing = const ProfileRelationGroup(),
    this.friendInfo = '',
  });

  final ProfileRelationGroup followedByFollowing;
  final String friendInfo;

  bool get hasSummary =>
      followedByFollowing.isNotEmpty || friendInfo.isNotEmpty;
}

class ProfileCommonFollowsOverview {
  const ProfileCommonFollowsOverview({
    this.mutualFollowing = const ProfileRelationGroup(),
    this.followedByFollowing = const ProfileRelationGroup(),
  });

  final ProfileRelationGroup mutualFollowing;
  final ProfileRelationGroup followedByFollowing;

  bool get isEmpty => mutualFollowing.isEmpty && followedByFollowing.isEmpty;
}

typedef DesktopProfileInfo = ({
  int? engagement,
  List<ProfileSection> sections,
  List<String> covers,
  String ipLocation,
  bool? isFollowing,
  bool? followMe,
});
