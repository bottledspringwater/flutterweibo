import 'package:flutterweibo/identity/user_identity.dart';
import 'package:flutterweibo/l10n/ui_text.dart';
import 'package:flutterweibo/profile/profile_api.dart';

enum ProfilePeopleKind {
  following(Copy.following),
  fans(Copy.followers),
  common(null),
  newFollowers(Copy.newFollowers);

  const ProfilePeopleKind(this.label);
  final Copy? label;
}

typedef ProfilePerson = ({
  String name,
  String? avatar,
  UserIdentity identity,
});

class PeopleListState {
  final users = <String, ProfilePerson>{};
  int nextPage = 1;
  bool loading = false;
  bool more = true;
  bool retryRefresh = false;
  Object? error;
}

class CommonSectionState {
  final users = <String, ProfileRelationUser>{};
  int? total;
  String? moreContainerId;
  int nextPage = 2;
  bool hasMore = false;
  bool loadingMore = false;
  Object? loadMoreError;

  void apply(ProfileRelationGroup group, {required bool reset}) {
    if (reset) users.clear();
    for (final u in group.users) {
      users.putIfAbsent(u.uid, () => u);
    }
    total = group.total;
    moreContainerId = group.moreContainerId;
    hasMore = group.moreContainerId != null && group.hasMore;
    nextPage = 2;
    loadMoreError = null;
  }

  ProfileRelationGroup toGroup() => ProfileRelationGroup(
        users: List<ProfileRelationUser>.unmodifiable(users.values),
        total: total,
        moreContainerId: moreContainerId,
        hasMore: hasMore,
      );
}
