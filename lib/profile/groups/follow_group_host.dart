import 'package:flutter/widgets.dart';

import '../../feed/home_boards.dart';
import 'follow_group_models.dart';

typedef FollowGroupsPostJson = Future<Map<String, dynamic>> Function(
    Uri uri, Map<String, dynamic> fields, void Function() beforeSend);
typedef FollowGroupsPostForm = Future<Map<String, dynamic>> Function(
    Uri uri, Map<String, String> fields, void Function() beforeSend);

/// Narrow view of the `FollowGroups` controller shared by its read and write
/// helpers, so they never touch controller-private state directly.
class FollowGroupsHost {
  const FollowGroupsHost({
    required this.owner,
    required this.isDisposed,
    required this.hasDesktopCredential,
    required this.readForOwner,
    required this.verifyDesktop,
    required this.applyGroupMutation,
    this.guardedPostJson,
    this.guardedPostForm,
    this.invalidateDirectory,
    this.onGroupsChanged,
  });

  final FollowGroupsOwner? Function() owner;
  final bool Function() isDisposed;
  final bool Function() hasDesktopCredential;
  final Future<Map<String, dynamic>> Function(FollowGroupsOwner opened, Uri uri)
      readForOwner;
  final Future<void> Function(FollowGroupsOwner opened, HomeBoardsApi api)
      verifyDesktop;
  final Future<void> Function(
          FollowGroupsOwner opened, List<String>? preferredCustomOrder)
      applyGroupMutation;
  final FollowGroupsPostJson? guardedPostJson;
  final FollowGroupsPostForm? guardedPostForm;
  final VoidCallback? invalidateDirectory;
  final VoidCallback? onGroupsChanged;

  HomeBoardsApi api(FollowGroupsOwner opened) =>
      HomeBoardsApi((uri) => readForOwner(opened, uri));
}
