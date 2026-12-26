import 'package:flutter/widgets.dart' show Locale;

import '../../l10n/ui_text.dart';
import '../chat_api.dart';
import '../chat_links.dart';

enum ChatGroupRole { none, member, admin, owner }

typedef GroupMessageDetails = ({
  Map<String, String> senderUids,
  Map<String, List<ChatLink>> links,
  Map<String, List<ChatMessageReaction>> reactions,
  Map<String, ChatReplyRef> replies,
});

class ChatGroupMember {
  const ChatGroupMember({
    required this.id,
    required this.name,
    this.avatar,
    required this.isAdmin,
  });
  final String id;
  final String name;
  final String? avatar;
  final bool isAdmin;
}

class ChatGroupInfo {
  const ChatGroupInfo({
    required this.id,
    required this.name,
    required this.owner,
    this.avatar,
    this.description,
    required this.members,
    required this.role,
    required this.isMember,
    this.membersComplete = false,
    this.canInvite = false,
    this.adminCount,
  });
  final String id;
  final String name;
  final String owner;
  final String? avatar;
  final String? description;
  final List<ChatGroupMember> members;
  final ChatGroupRole role;
  final bool isMember;

  /// Only a complete member list can confirm a member's absence after removal.
  final bool membersComplete;
  final bool canInvite;

  /// Null when canonical administrator IDs are missing or malformed.
  final int? adminCount;
  bool get canManage =>
      role == ChatGroupRole.owner || role == ChatGroupRole.admin;
}

class ChatGroupInvitation {
  const ChatGroupInvitation({required this.info, required this.pendingIds});
  final ChatGroupInfo info;
  final List<String> pendingIds;
}

class ChatRemoteException implements Exception {
  const ChatRemoteException(this.messageKey, {this.unconfirmed = false});
  final Copy messageKey;

  String get message => translateUi(messageKey, const Locale('zh'));
  final bool unconfirmed;
  @override
  String toString() => message;
}
