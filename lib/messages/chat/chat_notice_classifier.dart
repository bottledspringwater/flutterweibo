import '../../feed/feed_data.dart';

final _whitespaceRun = RegExp(r'\s+');
final _senderRecall = RegExp(r'''^(?:你|您|对方|管理员|群主|[“"']?.{1,48}?[”"']?)\s*撤回了一条(?:消息|成员消息|语音|图片|视频|文件)(?:[，,\s]*重新编辑)?[。.！!]?$''');
final _messageRecall = RegExp(r'^(?:该|此)?消息已(?:被)?撤回[。.！!]?$');
final _recalledItem = RegExp(r'^已撤回一条(?:消息|成员消息)[。.！!]?$');
final _englishRecall = RegExp(r'^(?:You|The other person|Admin) recalled a message\.?$');
final _followGreeting = RegExp(r'^(?:你已关注.+|对方已关注你|你们已(?:经)?(?:成为好友|互相关注))[，,]\s*现在可以开始聊天了?[！!。.]?$');
final _pendingFollow = RegExp(r'^(?:对方尚?未关注你|你们暂时还不是好友)[，,]\s*(?:在收到(?:对方)?回复前|在对方回复(?:你)?之前).+[。！!]?$');
final _replyLimit = RegExp(r'^在(?:收到)?对方回复(?:你)?之前[，,]\s*(?:最多|你)?(?:只[能可]|仅可)发送.+[。！!]?$');
final _conversationDivider = RegExp(r'^(?:以上(?:是|为)打招呼(?:的)?内容|以上(?:是|为)历史消息|以下(?:是|为)新消息|未关注人私信)[。！!]?$');
final _privacyRestriction = RegExp(r'^(?:由于|因|根据)(?:对方|用户)(?:的)?(?:隐私)?设置[，,]\s*(?:你|暂时|目前)?无法.+[。！!]?$');
final _messageProtection = RegExp(r'^对方(?:已)?开启了?(?:私信(?:保护|拦截)|消息拒收)[，,].+[。！!]?$');
final _rejectedMessage = RegExp(r'^(?:消息已发出[，,]但被对方拒收了|对方拒收了你的消息)[。！!]?$');
final _safetyReminder = RegExp(r'^(?:安全提示|防骗提醒|防诈骗提醒|风险提示|温馨提示|系统提示|系统通知|官方提示|交易提醒|私信提示)[:：].+$');
final _publicGroupReminder = RegExp(r'^尊敬的用户[，,]\s*群聊是网络公共空间[。，,].+$');
final _groupMembership = RegExp(r'^.{1,80}?(?:邀请.+加入了?群(?:聊)?|通过(?:扫描二维码|群分享)?加入了?群(?:聊)?|加入了?群(?:聊)?|退出了?群(?:聊)?|被(?:管理员|群主)?移出了?群(?:聊)?)[。.！!]?$');
final _groupRemoval = RegExp(r'^(?:你|您|管理员|群主)将.{1,48}?移出了?群(?:聊)?[。.！!]?$');
final _groupManagement = RegExp(r'^.{1,48}?(?:修改群名称?为.+|(?:开启|关闭|解除)了(?:全员|群)?禁言|成为了(?:群)?管理员|被(?:设为|取消了)(?:群)?管理员(?:身份)?|将群主转让给.+|转让群主给.+|已成为新群主)[。.！!]?$');
final _groupMute = RegExp(r'^已(?:开启|关闭|解除)(?:全员|群)?禁言[。.！!]?$');

final _officialNotices = [
  _senderRecall,
  _messageRecall,
  _recalledItem,
  _englishRecall,
  _followGreeting,
  _pendingFollow,
  _replyLimit,
  _conversationDivider,
  _privacyRestriction,
  _messageProtection,
  _rejectedMessage,
  _safetyReminder,
  _publicGroupReminder,
  _groupMembership,
  _groupRemoval,
  _groupManagement,
  _groupMute,
];

bool isOfficialChatNoticeText(String rawText) {
  final text = rawText.replaceAll(_whitespaceRun, ' ').trim();
  return text.isNotEmpty && _officialNotices.any((p) => p.hasMatch(text));
}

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
  bool hasSharedContentLink = false,
  bool hasNonNoticeLink = false,
  bool hasReply = false,
  bool hasReactions = false,
}) {
  if (hasImage || hasAttachment) return false;
  if (integer(row['dm_type']) == 9 ||
      weiboFlag(row['is_system']) == true ||
      (integer(row['sys_type']) ?? 0) > 0 ||
      integer(row['msg_type']) == 9 ||
      weiboFlag(row['is_recall']) == true ||
      weiboFlag(row['recalled']) == true ||
      integer(row['msg_status']) == 3 ||
      integer(row['recall_status']) == 1 ||
      sender == '0') return true;
  if (hasReply || hasReactions) return false;
  if (_hasCard(row)) return false;
  final objects = row['url_objects'];
  if (objects is List) {
    for (final object in objects.whereType<Map>()) {
      final info = object['info'];
      if (_hasCard(object) || (info is Map && _hasCard(info))) return false;
    }
  }
  if (hasSharedContentLink || hasNonNoticeLink) return false;
  if (isOfficialChatNoticeText(plainBody)) return true;
  if (hasContentLink) return false;
  if (type != 0 && !(type == 321 && (subtype ?? 0) == 0)) return true;
  return false;
}
