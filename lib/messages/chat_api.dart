import 'dart:io';
import '../l10n/copy.dart';
import '../feed/feed_data.dart';
import 'chat_links.dart';
import 'chat_file_attachment.dart';
import 'message_sync.dart';

enum ChatFolder { direct, groups, requests }

typedef ChatConversation = ({
  String id,
  bool group,
  bool request,
  String title,
  String preview,
  int unread,
  String? avatar,
  String? ext,
});

extension ChatConversationHistoryPolicy on ChatConversation {
  // Confirmed official customer-service account from its existing inbox entry.
  // History GETs can start its bot; names and ordinary verified users are not
  // evidence of that behavior. The same numeric group ID is unrelated.
  bool get requiresExplicitHistoryRead => !group && id == '2016713117';
}

typedef ChatMessage = ({
  String id,
  String sender,
  String text,
  bool mine,
  String? senderAvatar,
  bool showMemberAvatar,
  bool isNotice,
  bool deleted,
  List<ChatLink> links,
  PostImage? image,
  ChatFileAttachment? attachment,
});

Map<String, dynamic> chatConversationToCache(ChatConversation chat) => {
      'id': chat.id,
      'group': chat.group,
      'request': chat.request,
      'title': chat.title,
      'preview': chat.preview,
      'unread': chat.unread,
      'avatar': chat.avatar,
      'ext': chat.ext,
    };

ChatConversation chatConversationFromCache(Map<String, dynamic> row) => (
      id: row['id'] as String,
      group: row['group'] as bool,
      request: row['request'] as bool,
      title: row['title'] as String,
      preview: row['preview'] as String,
      unread: row['unread'] as int,
      avatar: row['avatar'] as String?,
      ext: row['ext'] as String?,
    );

Map<String, dynamic> chatMessageToCache(ChatMessage message) => {
      'id': message.id,
      'sender': message.sender,
      'text': message.text,
      'mine': message.mine,
      'avatar': message.senderAvatar,
      'showAvatar': message.showMemberAvatar,
      'isNotice': message.isNotice,
      'attachment': message.deleted ? null : message.attachment?.toJson(),
      'deleted': message.deleted,
      'image': message.deleted || message.image == null
          ? null
          : {
              'original_image': {
                'url': message.image!.fullUrl,
                'width': message.image!.width,
                'height': message.image!.height
              },
              'thumbnail': {'url': message.image!.thumbnailUrl},
            },
      'links': [
        for (final link in message.links)
          {'url': link.url, 'title': link.title},
      ],
    };

ChatMessage chatMessageFromCache(Map<String, dynamic> row) => (
      id: row['id'] as String,
      sender: row['sender'] as String,
      text: row['text'] as String,
      mine: row['mine'] as bool,
      senderAvatar: row['avatar'] as String?,
      showMemberAvatar: row['showAvatar'] as bool,
      isNotice: row['isNotice'] == true,
      deleted: row['deleted'] == true,
      links: parseChatLinks('', {'url_objects': row['links']}),
      image: row['deleted'] == true ? null : _chatImage(row['image']),
      attachment: row['deleted'] == true
          ? null
          : ChatFileAttachment.parse(row['attachment']),
    );

PostImage? _chatImage(Object? value) {
  final attachment = asMap(value),
      original = asMap(asMap(value)['original_image']);
  final full = imageUrl(original['url']);
  if (full == null) return null;
  return PostImage(
      fullUrl: full,
      thumbnailUrl: imageUrl(asMap(attachment['thumbnail'])['url']) ?? full,
      width: integer(original['width']),
      height: integer(original['height']));
}

class ChatApi {
  const ChatApi(
      {required this.getJson,
      required this.sendText,
      required this.uid,
      this.sendPhoto,
      this.sendFile,
      this.isCurrent});
  final Future<Map<String, dynamic>> Function(Uri) getJson;
  final Future<void> Function(ChatConversation, String) sendText;
  final String uid;
  final Future<void> Function(ChatConversation, File, String)? sendPhoto;
  final Future<void> Function(ChatConversation, File, String, String)? sendFile;
  final bool Function()? isCurrent;

  static int? parseGroupUnreadTotal(Map<String, dynamic> json) {
    if (json['ok'] != 1 && json['ok'] != true) return null;
    final data = json['data'];
    final envelope = asMap(data);
    final rows = data is List ? data : envelope['data'];
    if (rows is! List) return null;
    var total = 0;
    for (final raw in rows) {
      final row = asMap(raw);
      final scheme = Uri.tryParse('${row['scheme'] ?? ''}');
      if (scheme == null ||
          (scheme.hasAuthority && scheme.host != 'm.weibo.cn') ||
          scheme.path != '/message/chat') continue;
      final Map<String, String> query;
      try {
        query = scheme.queryParameters;
      } on FormatException {
        continue;
      } on ArgumentError {
        continue;
      }
      final gid = query['gid'];
      if (gid == null || !RegExp(r'^[1-9]\d*$').hasMatch(gid)) continue;
      final unread = integer(row['unread']) ?? 0;
      if (unread > 0) total += unread;
    }
    return total;
  }

  Future<({List<ChatConversation> items, bool more})> conversations(int page,
      {bool requests = false}) async {
    final json = await getJson(Uri.https(
        'm.weibo.cn',
        requests ? '/message/notelist' : '/message/msglist',
        {'page': '$page'}));
    requireSuccess(json);
    final data = json['data'];
    final envelope = asMap(data);
    final rows = data is List ? data : envelope['data'];
    if (rows is! List)
      throw const FeedException(Copy.unableToLoadConversations);
    final items = <ChatConversation>[];
    for (final raw in rows) {
      final row = asMap(raw);
      final user = asMap(row['user']);
      final scheme = Uri.tryParse('${row['scheme'] ?? ''}');
      if (scheme == null ||
          (scheme.hasAuthority && scheme.host != 'm.weibo.cn') ||
          scheme.path != '/message/chat') continue;
      final Map<String, String> query;
      try {
        query = scheme.queryParameters;
      } on FormatException {
        continue;
      } on ArgumentError {
        continue;
      }
      final group = query['gid'] != null;
      final id = group ? query['gid'] : query['uid'];
      if (id == null || !RegExp(r'^[1-9]\d*$').hasMatch(id)) continue;
      final title = plainText('${row['title'] ?? user['screen_name'] ?? ''}');
      items.add((
        id: id,
        group: group,
        request: requests || query['unfollowing'] == '1',
        title: title.isEmpty ? (group ? '群聊' : '微博用户') : title,
        preview: plainText('${row['text'] ?? ''}'),
        unread: integer(row['unread']) ?? 0,
        avatar: imageUrl(user['avatar_large']) ??
            imageUrl(user['profile_image_url']),
        ext: query['ext'],
      ));
    }
    final maxPage = integer(envelope['maxPage']);
    return (
      items: items,
      more: rows.isNotEmpty && (maxPage == null || page < maxPage)
    );
  }

  Future<List<ChatMessage>> history(ChatConversation chat,
      {String? olderThan, bool userInitiated = false}) async {
    if (isCurrent?.call() == false) {
      throw const FeedException(Copy.yourLoginHasChangedTryAgain2);
    }
    if (chat.requiresExplicitHistoryRead && !userInitiated) {
      throw const FeedException(Copy.refreshMessages);
    }
    final json = await getJson(Uri.https(
        'm.weibo.cn', chat.group ? '/api/groupchat/list' : '/api/chat/list', {
      if (chat.group) 'gid': chat.id else 'uid': chat.id,
      if (!chat.group) 'unfollowing': chat.request ? '1' : '0',
      if (chat.ext case final ext?) 'ext': ext,
      'count': '20',
      if (olderThan != null) (chat.group ? 'max_mid' : 'max_id'): olderThan,
    }));
    if (isCurrent?.call() == false) {
      throw const FeedException(Copy.yourLoginHasChangedTryAgain2);
    }
    requireSuccess(json);
    final data = asMap(json['data']);
    final raw = data['msgs'];
    if (raw == null && json['data'] is Map) return [];
    if (raw is! List)
      throw const FeedException(Copy.unableToLoadMessageHistory);
    final users = asMap(data['users']);
    final messages = <ChatMessage>[];
    for (final value in chat.group ? raw : raw.reversed) {
      final row = asMap(value);
      final id = '${row['idstr'] ?? row['id'] ?? row['mid'] ?? ''}';
      if (id.isEmpty) continue;
      final fromUser = asMap(row['from_user']);
      final sender =
          '${row['sender_id'] ?? fromUser['idstr'] ?? fromUser['id'] ?? ''}';
      final member = asMap(users[sender]);
      final type = integer(row['type']) ?? 0;
      final subtype = integer(row['sub_type']);
      final deleted = explicitlyDeleted(row);
      final body = '${row['text'] ?? row['content'] ?? ''}';
      final image = deleted ? null : _chatImage(row['attachment']);
      final attachment =
          deleted || image != null ? null : ChatFileAttachment.parse(row['attachment']);
      final text = plainText(body);
      final links = deleted ? const <ChatLink>[] : parseChatLinks(body, row);
      final notice = type != 0 &&
          links.isEmpty &&
          image == null &&
          attachment == null &&
          (type != 321 ||
              (subtype ?? 0) > 0 ||
              (integer(row['dm_type']) == 9 && subtype == 0));
      messages.add((
        id: id,
        mine: sender == uid,
        sender: plainText(
            '${row['sender_screen_name'] ?? member['screen_name'] ?? fromUser['screen_name'] ?? ''}'),
        deleted: deleted,
        links: links,
        image: image,
        attachment: attachment,
        senderAvatar: imageUrl(member['profile_image_url']) ??
            imageUrl(fromUser['profile_image_url']),
        showMemberAvatar:
            chat.group && sender.isNotEmpty && sender != uid && !notice,
        isNotice: chat.group && notice,
        text: text.isEmpty && image == null && links.isEmpty && attachment == null
            ? '此消息类型暂不支持显示'
            : text,
      ));
    }
    if (raw.isNotEmpty && messages.isEmpty) {
      throw const FeedException(Copy.thisMessageFormatIsNotSupportedYet);
    }
    return messages;
  }
}
