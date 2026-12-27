import '../../feed/feed_data.dart';

final _recallNotice = RegExp(r'^(?:你|对方|.{1,32}?)撤回了一条(?:消息|成员消息)$');
final _followFriendNotice =
    RegExp(r'^(?:你已关注.+|你们已经成为好友)[，,]\s*现在可以开始聊天了?[！!。.]?$');
final _dmBoundaryNotice =
    RegExp(r'^(?:对方尚未关注你[，,]\s*在收到回复前.+|以上是打招呼的内容|以上为历史消息)[。！!]?$');
final _securityPrefixNotice =
    RegExp(r'^(?:安全提示[:：]|防骗提醒[:：]|系统提示[:：]).+');
final _groupEventNotice = RegExp(
    r'^(?:.{1,32}?(?:加入了群聊|退出了群聊|被移出群聊|修改群名为.+|开启了全员禁言|关闭了全员禁言)|管理员撤回了一条成员消息)$');
final _officialNotices = [
  _recallNotice,
  _followFriendNotice,
  _dmBoundaryNotice,
  _securityPrefixNotice,
  _groupEventNotice,
];

bool _hasCard(Map row) {
  for (final key in const ['status', 'mblog', 'page_info', 'card_info']) {
    final card = row[key];
    if (card is Map && card.isNotEmpty) return true;
  }
  return false;
}

bool isSystemChatNotice({
  required Map<String, dynamic> row,
  required int type,
  required int? subtype,
  required String sender,
  required String plainBody,
  required bool hasImage,
  required bool hasAttachment,
  bool hasContentLink = false,
}) {
  if (hasImage || hasAttachment) return false;
  if (integer(row['dm_type']) == 9 ||
      row['is_system'] == true ||
      row['is_system'] == 1 ||
      (integer(row['sys_type']) ?? 0) > 0 ||
      integer(row['msg_type']) == 9 ||
      sender == '0') return true;
  if (hasContentLink || _hasCard(row)) return false;
  final objects = row['url_objects'];
  if (objects is List) {
    for (final object in objects.whereType<Map>()) {
      final info = object['info'];
      if (_hasCard(object) || (info is Map && _hasCard(info))) return false;
    }
  }
  if (type != 0 && !(type == 321 && (subtype ?? 0) == 0)) return true;
  final text = plainBody.trim();
  return text.isNotEmpty && _officialNotices.any((p) => p.hasMatch(text));
}
