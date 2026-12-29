import 'dart:convert';
import 'dart:io';
import 'package:clock/clock.dart';
import '../l10n/copy.dart';
import '../feed/feed_data.dart';
import '../performance/fast_patterns.dart';
import 'chat/chat_notice_classifier.dart';
import 'chat_links.dart';
import 'chat_file_attachment.dart';
import 'message_sync.dart';

final _epochDigitsPattern = RegExp(r'^\d{10,13}$');
final _fallbackDateTimePattern = RegExp(
  r'^(\d{4})[-/](\d{1,2})[-/](\d{1,2})(?:[T ](\d{1,2}):(\d{2})(?::(\d{2}))?)?$',
);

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

typedef ChatReplyRef = ({String id, String sender, String text});

ChatReplyRef? parseChatReplyRef(Object? rowOrMap) {
  final row = asMap(rowOrMap);
  final source = asMap(row['source_msg']);
  final id = '${source['idstr'] ?? source['id'] ?? source['mid'] ?? ''}'.trim();
  if (id.isNotEmpty && id != '0') {
    final fromUser = asMap(source['from_user']);
    return (
      id: id,
      sender: plainText(
              '${source['sender_screen_name'] ?? source['screen_name'] ?? fromUser['screen_name'] ?? ''}')
          .trim(),
      text: plainText('${source['text'] ?? source['content'] ?? ''}').trim(),
    );
  }
  Object? ext = row['ext_text'];
  if (ext is String) {
    try {
      ext = jsonDecode(ext);
    } on FormatException {
      return null;
    }
  }
  final rawId = '${asMap(ext)['source_msg_id'] ?? ''}'.trim();
  if (!isPositiveNumericId(rawId)) return null;
  return (id: rawId, sender: '', text: '');
}

typedef ChatMessageReaction = ({String name, int count, bool selected});

typedef ChatUnreadSummary = ({
  String id,
  bool group,
  bool request,
  String title,
  String preview,
  int unread,
});

typedef ChatMessage = ({
  String? senderUid,
  String id,
  String sender,
  String text,
  bool mine,
  String? senderAvatar,
  bool showMemberAvatar,
  bool isNotice,
  bool deleted,
  List<ChatLink> links,
  ChatReplyRef? reply,
  List<ChatMessageReaction> reactions,
  PostImage? image,
  ChatFileAttachment? attachment,
  DateTime? sentAt,
});

String normalizeChatReactionName(String value) {
  final name = value.trim();
  return name.startsWith('[') && name.endsWith(']')
      ? name.substring(1, name.length - 1).trim()
      : name;
}

List<ChatMessageReaction> parseChatReactions(Object? rowOrInfo) {
  final row = asMap(rowOrInfo);
  final info = row['attitude_info'];
  final raw = switch (rowOrInfo) {
    List() => rowOrInfo,
    _ when info is List => info,
    _ => asMap(info)['attitudes'] ?? row['attitudes'],
  };
  if (raw is! List) return const [];
  final reactions = <ChatMessageReaction>[];
  for (final value in raw) {
    final item = asMap(value);
    final rawName = item['name'];
    if (rawName is! String) continue;
    final name = normalizeChatReactionName(rawName);
    final count = integer(item['count']);
    if (name.isEmpty || count == null || count <= 0) continue;
    final selected = item['selected'];
    reactions.add((
      name: name,
      count: count,
      selected: selected == 1 || selected == true || selected == '1',
    ));
  }
  return List.unmodifiable(reactions);
}

DateTime? _parseChatTimeCandidate(Object? value) {
  if (value == null) return null;
  if (value is num) {
    final epoch = value.toInt();
    if (epoch >= 100000000000) {
      return DateTime.fromMillisecondsSinceEpoch(epoch, isUtc: true);
    }
    if (epoch >= 1000000000) {
      return DateTime.fromMillisecondsSinceEpoch(epoch * 1000, isUtc: true);
    }
    return null;
  }
  final trimmed = '$value'.trim();
  if (trimmed.isEmpty || trimmed == '0') return null;
  if (_epochDigitsPattern.hasMatch(trimmed)) {
    final epoch = int.tryParse(trimmed);
    if (epoch == null) return null;
    return trimmed.length >= 12
        ? DateTime.fromMillisecondsSinceEpoch(epoch, isUtc: true)
        : DateTime.fromMillisecondsSinceEpoch(epoch * 1000, isUtc: true);
  }
  final parsed = parseWeiboTime(trimmed);
  if (parsed != null) return parsed;
  final fallback = _fallbackDateTimePattern.firstMatch(trimmed);
  if (fallback == null) return null;
  return DateTime(
    int.parse(fallback[1]!),
    int.parse(fallback[2]!),
    int.parse(fallback[3]!),
    int.parse(fallback[4] ?? '0'),
    int.parse(fallback[5] ?? '0'),
    int.parse(fallback[6] ?? '0'),
  );
}

DateTime? parseChatMessageTime(Object? createdAt,
    [Object? time, Object? createTime]) {
  for (final candidate in [createdAt, time, createTime]) {
    final parsed = _parseChatTimeCandidate(candidate);
    if (parsed != null) return parsed;
  }
  return null;
}

Object formatChatMessageTime(DateTime sentAt, {DateTime? now}) {
  final local = sentAt.toLocal();
  final reference = (now ?? clock.now()).toLocal();
  final diff = reference.difference(local);
  if (diff < const Duration(days: 7) && diff > const Duration(minutes: -5)) {
    if (diff < const Duration(minutes: 1)) return Copy.justNow;
    if (diff < const Duration(hours: 1)) {
      return CopyMessage(Copy.message0minago, ['${diff.inMinutes}']);
    }
    if (diff < const Duration(days: 1)) {
      return CopyMessage(Copy.message0hrago, ['${diff.inHours}']);
    }
    return CopyMessage(Copy.message0daysago, ['${diff.inDays}']);
  }
  String two(int value) => '$value'.padLeft(2, '0');
  final clockText = '${two(local.hour)}:${two(local.minute)}';
  return '${local.year == reference.year ? '' : '${local.year}-'}${two(local.month)}-${two(local.day)} $clockText';
}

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

ChatReplyRef? _cachedReply(Object? value) {
  if (value is! Map) return null;
  final row = asMap(value);
  final id = '${row['id'] ?? ''}'.trim();
  if (id.isEmpty || id == '0') return null;
  return (
    id: id,
    sender: '${row['sender'] ?? ''}',
    text: '${row['text'] ?? ''}'
  );
}

const chatCacheSchemaVersion = 2;

int _chatCacheNoticeStamp(
    {required String text, required bool isNotice, required bool deleted}) {
  var h = 0x811c9dc5;
  for (final u in '${isNotice ? 1 : 0}${deleted ? 1 : 0}|$text'.codeUnits) {
    h = ((h ^ u) * 0x01000193) & 0xffffffff;
  }
  return h;
}

Map<String, dynamic> chatMessageToCache(ChatMessage message) => {
      'schemaVersion': chatCacheSchemaVersion,
      'noticeStamp': _chatCacheNoticeStamp(
          text: message.text,
          isNotice: message.isNotice,
          deleted: message.deleted),
      'id': message.id,
      'sender': message.sender,
      if (message.senderUid != null) 'senderUid': message.senderUid,
      'text': message.text,
      'mine': message.mine,
      'avatar': message.senderAvatar,
      'showAvatar': message.showMemberAvatar,
      'isNotice': message.isNotice,
      'attachment': message.deleted ? null : message.attachment?.toJson(),
      'deleted': message.deleted,
      'reply': message.deleted || message.reply == null
          ? null
          : {
              'id': message.reply!.id,
              'sender': message.reply!.sender,
              'text': message.reply!.text,
            },
      'sentAt': message.sentAt?.millisecondsSinceEpoch,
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
      'reactions': [
        if (!message.deleted)
          for (final r in message.reactions)
            {'name': r.name, 'count': r.count, 'selected': r.selected},
      ],
    };

bool _isSharedWeiboContentLink(ChatLink link) =>
    sharedWeiboPostId(link.url) != null ||
    weiboLiveIdFromUri(Uri.tryParse(link.url)) != null;

bool _isNonNoticeChatLink(ChatLink link) =>
    sharedWeiboProfileId(link.url) == null &&
    !const {
      'help.weibo.com',
      'kefu.weibo.com',
      'service.account.weibo.com',
    }.contains(Uri.tryParse(link.url)?.host.toLowerCase());

ChatMessage chatMessageFromCache(Map<String, dynamic> row) {
  final deleted = row['deleted'] == true;
  final image = deleted ? null : _chatImage(row['image']);
  final attachment =
      deleted ? null : ChatFileAttachment.parse(row['attachment']);
  final rawLinks = parseChatLinks('', {'url_objects': row['links']});
  final text = row['text'] as String;
  final cachedNotice = row['isNotice'];
  final trusted = row['schemaVersion'] == chatCacheSchemaVersion &&
      cachedNotice is bool &&
      row['noticeStamp'] ==
          _chatCacheNoticeStamp(
              text: text, isNotice: cachedNotice, deleted: deleted);
  final notice = trusted
      ? cachedNotice
      : cachedNotice == true ||
          (!deleted &&
              image == null &&
              attachment == null &&
              !rawLinks.any(_isNonNoticeChatLink) &&
              isOfficialChatNoticeText(text));
  return (
    id: row['id'] as String,
    sender: row['sender'] as String,
    senderUid: row['senderUid'] is String &&
            isPositiveNumericId(row['senderUid'] as String)
        ? row['senderUid'] as String
        : null,
    text: text,
    mine: row['mine'] == true,
    senderAvatar: row['avatar'] as String?,
    showMemberAvatar: row['showAvatar'] == true && !notice && !deleted,
    isNotice: notice,
    deleted: deleted,
    links: notice ? const <ChatLink>[] : rawLinks,
    reply: deleted ? null : _cachedReply(row['reply']),
    reactions: deleted ? const [] : parseChatReactions(row['reactions']),
    image: image,
    attachment: attachment,
    sentAt: switch (row['sentAt']) {
      final int ms => DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true),
      final String raw => parseChatMessageTime(raw),
      _ => null,
    },
  );
}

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
      this.sendPhotoWithReply,
      this.sendFileWithReply,
      this.isCurrent});
  final Future<Map<String, dynamic>> Function(Uri) getJson;
  final Future<void> Function(ChatConversation, String) sendText;
  final String uid;
  final Future<void> Function(ChatConversation, File, String)? sendPhoto;
  final Future<void> Function(ChatConversation, File, String, String)? sendFile;
  final Future<void> Function(
          ChatConversation, File, String, String replyMessageId)?
      sendPhotoWithReply;
  final Future<void> Function(
          ChatConversation, File, String, String, String replyMessageId)?
      sendFileWithReply;
  final bool Function()? isCurrent;

  static int? parseGroupUnreadTotal(Map<String, dynamic> json) =>
      parseInboxUnreadTotals(json)?.groups;

  static ({int direct, int groups})? parseInboxUnreadTotals(
      Map<String, dynamic> json,
      {Set<String> mutedConversationKeys = const {}}) {
    var direct = 0, groups = 0;
    final valid = _visitUnread(json, mutedConversationKeys,
        (row, query, id, group, unread) {
      if (group) {
        groups += unread;
      } else {
        direct += unread;
      }
    });
    return valid ? (direct: direct, groups: groups) : null;
  }

  static List<ChatUnreadSummary> parseInboxUnreadSummaries(
      Map<String, dynamic> json,
      {Set<String> mutedConversationKeys = const {}}) {
    final items = <ChatUnreadSummary>[];
    _visitUnread(json, mutedConversationKeys, (row, query, id, group, unread) {
      final user = asMap(row['user']);
      final title = plainText('${row['title'] ?? user['screen_name'] ?? ''}');
      items.add((
        id: id,
        group: group,
        request: query['unfollowing'] == '1',
        title: title.isEmpty ? (group ? '群聊' : '微博用户') : title,
        preview: plainText('${row['text'] ?? ''}'),
        unread: unread,
      ));
    });
    return items;
  }

  static bool _visitUnread(
      Map<String, dynamic> json,
      Set<String> muted,
      void Function(
              Map<String, dynamic>, Map<String, String>, String, bool, int)
          visit) {
    if (json['ok'] != 1 && json['ok'] != true) return false;
    final data = json['data'];
    final envelope = asMap(data);
    final rows = data is List ? data : envelope['data'];
    if (rows is! List) return false;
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
      final id = gid ?? query['uid'];
      if (id == null || !isPositiveNumericId(id)) continue;
      final unread = integer(row['unread']) ?? 0;
      if (unread <= 0 || muted.contains('${gid != null ? 'group' : 'dm'}:$id'))
        continue;
      visit(row, query, id, gid != null, unread);
    }
    return true;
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
      if (id == null || !isPositiveNumericId(id)) continue;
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
      final attachment = deleted || image != null
          ? null
          : ChatFileAttachment.parse(row['attachment']);
      final senderName = plainText(
          '${row['sender_screen_name'] ?? member['screen_name'] ?? fromUser['screen_name'] ?? ''}');
      final text = plainText(body);
      final rawLinks = deleted ? const <ChatLink>[] : parseChatLinks(body, row);
      final hasContentLink =
          rawLinks.any((link) => sharedWeiboProfileId(link.url) == null);
      final notice = isSystemChatNotice(
        row: row,
        type: type,
        subtype: subtype,
        sender: sender,
        plainBody: text,
        hasImage: image != null,
        hasAttachment: attachment != null,
        hasContentLink: hasContentLink,
        hasNonNoticeLink: rawLinks.any(_isNonNoticeChatLink),
        hasReply: !deleted && parseChatReplyRef(row) != null,
        hasReactions: !deleted && parseChatReactions(row).isNotEmpty,
        hasSharedContentLink: rawLinks.any(_isSharedWeiboContentLink),
      );
      final links = notice ? const <ChatLink>[] : rawLinks;
      final sentAt = parseChatMessageTime(
          row['created_at'], row['time'], row['create_time']);
      messages.add((
        id: id,
        mine: sender == uid,
        senderUid: isPositiveNumericId(sender) ? sender : null,
        sender: senderName,
        deleted: deleted,
        links: links,
        reply: deleted ? null : parseChatReplyRef(row),
        reactions: deleted ? const [] : parseChatReactions(row),
        image: image,
        attachment: attachment,
        senderAvatar: imageUrl(member['profile_image_url']) ??
            imageUrl(fromUser['profile_image_url']),
        showMemberAvatar:
            chat.group && sender.isNotEmpty && sender != uid && !notice,
        isNotice: notice,
        text:
            text.isEmpty && image == null && links.isEmpty && attachment == null
                ? '此消息类型暂不支持显示'
                : text,
        sentAt: sentAt,
      ));
    }
    if (raw.isNotEmpty && messages.isEmpty) {
      throw const FeedException(Copy.thisMessageFormatIsNotSupportedYet);
    }
    return messages;
  }
}
