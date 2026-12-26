import '../../feed/feed_data.dart';
import '../../identity/user_identity.dart';
import '../../l10n/copy.dart';

typedef FollowGroupsOwner = (String uid, int mobile, int desktop);

enum FollowGroupNameError { empty, tooLong }

/// Validates a custom follow-group name against Weibo's 1..8 character rule.
FollowGroupNameError? followGroupNameError(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return FollowGroupNameError.empty;
  if (trimmed.runes.length > 8) return FollowGroupNameError.tooLong;
  return null;
}

class EditableFollowGroup {
  const EditableFollowGroup({
    required this.listId,
    required this.name,
    required this.isSystem,
    required this.isPublic,
    this.memberCount,
    this.memberExists = false,
  });

  final String listId;
  final String name;
  final bool isSystem;
  final bool isPublic;
  final int? memberCount;
  final bool memberExists;

  bool get isEditable => !isSystem;
}

typedef UserFollowGroupsState = ({
  List<EditableFollowGroup> groups,
  Set<String> memberListIds,
  bool? isSpecialFollow,
});

class FollowGroupsSessionUnavailable implements Exception {
  const FollowGroupsSessionUnavailable();
}

/// Thrown by batch group writes when at least one chunk was committed on the
/// server before a later chunk failed. [committedUids] lists the accounts whose
/// membership already changed so callers can reconcile their UI.
class FollowGroupBatchPartialFailure extends FeedException {
  FollowGroupBatchPartialFailure({
    required this.committedUids,
    required this.cause,
  }) : super(
          _feed(cause)?.displayMessage ?? Copy.followGroupsActionFailed,
          needsSession: _feed(cause)?.needsSession ?? false,
          rateLimited: _feed(cause)?.rateLimited ?? false,
          kind: _feed(cause)?.kind,
        );

  static FeedException? _feed(Object cause) =>
      cause is FeedException ? cause : null;

  final List<String> committedUids;
  final Object cause;
}

class FollowGroupMember {
  const FollowGroupMember(
      this.uid, this.name, this.avatar, this.bio, this.identity);

  final String uid, name, bio;
  final String? avatar;
  final UserIdentity identity;
}

typedef FollowGroupMemberPage = ({
  List<FollowGroupMember> members,
  bool hasMore,
  String listId,
});
