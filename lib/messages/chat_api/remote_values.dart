import '../../feed/feed_data.dart';
import '../../l10n/ui_text.dart';
import '../../performance/fast_patterns.dart';
import '../chat_api.dart';
import 'remote_models.dart';

final _groupNameForbidden = RegExp(r'[\r\n\x00]');

Map<String, dynamic>? chatRemoteMap(Object? value) =>
    value is Map<String, dynamic> ? value : null;

String chatRemoteText(Object? value, String fallback) {
  final result = value is String ? plainText(value).trim() : '';
  return result.isEmpty ? fallback : result;
}

String chatRemoteFirstText(List<Object?> values, String fallback) {
  for (final value in values) {
    final text = chatRemoteText(value, '');
    if (text.isNotEmpty) return text;
  }
  return fallback;
}

String? chatRemoteId(Object? value) {
  if (value is! String && value is! int) return null;
  final string = value.toString();
  return isPositiveNumericId(string) ? string : null;
}

void requireChatRemoteId(String value) {
  if (chatRemoteId(value) == null) {
    throw ArgumentError.value(value, 'id', 'Invalid ID');
  }
}

int? chatRemoteNonNegativeInt(Object? value) {
  if (value is int) return value >= 0 ? value : null;
  if (value is String && isAsciiDigits(value)) return int.tryParse(value);
  return null;
}

bool? chatRemoteFlag(Object? value) {
  if (value is bool) return value;
  if (value is int && (value == 0 || value == 1)) return value == 1;
  if (value is String && (value == '0' || value == '1')) return value == '1';
  return null;
}

List<dynamic> chatRemoteRows(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return const [];
  if (value is List) return value;
  throw const ChatRemoteException(Copy.chatRemoteSearchFailed);
}

ChatRemoteException chatRemoteUnconfirmed() =>
    const ChatRemoteException(Copy.chatGroupActionUnconfirmed,
        unconfirmed: true);

int chatRemoteTextWeight(String value) =>
    value.codeUnits.fold<int>(0, (sum, unit) => sum + (unit > 255 ? 2 : 1));

String chatRemoteGroupName(String name) {
  final value = name.trim();
  // Official _stringBitLength: at most 15 CJK or 30 Latin-1 characters.
  if (value.isEmpty ||
      chatRemoteTextWeight(value) > 30 ||
      value.contains(_groupNameForbidden)) {
    throw ArgumentError.value(name, 'name', 'Invalid group name');
  }
  return value;
}

void requireChatRemoteManager(ChatGroupInfo group) {
  if (!group.canManage) {
    throw const ChatRemoteException(Copy.chatGroupManageDenied);
  }
}

ChatGroupMember? chatRemoteMember(ChatGroupInfo group, String id) {
  for (final member in group.members) {
    if (member.id == id) return member;
  }
  return null;
}

ChatConversation chatRemoteConversation(
        String id, bool group, Map<String, dynamic> row) =>
    (
      id: id,
      group: group,
      request: false,
      title: chatRemoteFirstText([
        row['remark'],
        row['name'],
        row['screen_name'],
        row['nickname'],
        row['groupname'],
        row['system_name'],
      ], group ? '群聊' : '微博用户'),
      preview: '',
      unread: 0,
      avatar: imageUrl(row['profile_image_url']) ??
          imageUrl(row['avatar_large']) ??
          imageUrl(row['avatar']) ??
          imageUrl(row['round_avatar_large']),
      ext: null,
    );

void chatRemoteCheckFailure(Map<String, dynamic> result,
    {bool isRecall = false, Copy failure = Copy.chatGroupActionFailed}) {
  if (isRecall &&
      [result['error_msg'], result['error'], result['msg']]
          .whereType<String>()
          .any((message) =>
              message.contains('三分钟') ||
              message.toLowerCase().contains('over 3 mins'))) {
    throw const ChatRemoteException(Copy.chatRecallExpired);
  }
  if ((result['error'] != null && result['error'] != '') ||
      result['error_code'] != null ||
      (failure != Copy.chatGroupActionFailed &&
          chatRemoteFlag(result['ok']) == false) ||
      chatRemoteFlag(result['result']) == false) {
    throw ChatRemoteException(failure);
  }
}
