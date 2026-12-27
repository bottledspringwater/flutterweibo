import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../../detail/original_post_draft.dart';
import '../../feed/feed_data.dart';
import '../../l10n/copy.dart';
import '../chat_api.dart';
import '../chat_remote_api.dart';
import 'chat_attachment_staging.dart';

final _numeric = RegExp(r'^[0-9]{1,100}$');
final _mediaName = RegExp(r'^[0-9]+-[0-9]+(?:\.[a-zA-Z0-9]+)?$');

bool isChatDeliveryFailure(Object error) {
  const unknown = Copy.deliveryCouldNotBeConfirmedRefreshThe;
  if (error is FeedException) {
    return error.displayMessage == unknown ||
        error.displayMessage == Copy.unableToConnectToWeiboCheckYour ||
        error.displayMessage == Copy.networkRequestFailedTryAgainOrCheck ||
        error.displayMessage == Copy.unableToConnectToWeiboTheAction ||
        error.effectiveKind == FeedErrorKind.network ||
        error.effectiveKind == FeedErrorKind.timeout;
  }
  if (error is ChatRemoteException) {
    return error.unconfirmed || error.messageKey == unknown;
  }
  return true;
}

class ChatFailedMessage {
  ChatFailedMessage({
    required this.text,
    this.photoPaths = const [],
    this.filePath,
    this.fileName,
    this.reply,
    this.atAll = false,
    this.errorMessage,
    String? localId,
    DateTime? createdAt,
  })  : createdAt = createdAt ?? DateTime.now(),
        localId = localId ??
            '${DateTime.now().microsecondsSinceEpoch}${Random.secure().nextInt(1 << 30)}';

  final String localId;
  String text;
  List<String> photoPaths;
  String? filePath;
  final String? fileName;
  ChatReplyRef? reply;
  final bool atAll;
  final DateTime createdAt;
  Object? errorMessage;
  bool retrying = false;

  List<String> get paths => [...photoPaths, if (filePath != null) filePath!];

  Map<String, dynamic> toJson() => {
        'id': localId,
        'text': text,
        'photos': photoPaths.map((p) => File(p).uri.pathSegments.last).toList(),
        if (filePath != null) 'file': File(filePath!).uri.pathSegments.last,
        'name': fileName,
        'atAll': atAll,
        'created': createdAt.millisecondsSinceEpoch,
        if (reply case final r?) 'reply': [r.id, r.sender, r.text],
        if (errorMessage case final Copy key) 'error': key.name,
        if (errorMessage case final String detail) 'detail': detail,
      };

  factory ChatFailedMessage.read(Map row, Directory media) {
    final id = row['id'] as String;
    if (!_numeric.hasMatch(id)) throw const FormatException();
    String path(dynamic name) {
      if (name is! String ||
          !name.startsWith('$id-') ||
          !_mediaName.hasMatch(name)) throw const FormatException();
      return '${media.path}/$name';
    }

    final r = row['reply'] as List?;
    return ChatFailedMessage(
      localId: id,
      createdAt: DateTime.fromMillisecondsSinceEpoch(row['created'] as int),
      text: row['text'] as String,
      photoPaths: (row['photos'] as List).map(path).toList(),
      filePath: row['file'] == null ? null : path(row['file']),
      fileName: row['name'] as String?,
      atAll: row['atAll'] == true,
      reply: r == null
          ? null
          : (id: r[0] as String, sender: r[1] as String, text: r[2] as String),
      errorMessage: row['detail'] ??
          Copy.values.where((key) => key.name == row['error']).firstOrNull,
    );
  }
}

class ChatOutboxStore {
  ChatOutboxStore(this.directory, this.uid, this.chat);
  final Future<Directory> Function()? directory;
  final String uid;
  final ChatConversation chat;
  final items = <ChatFailedMessage>[];
  File? _index;
  Directory? _media;
  Future<void>? _ready;

  bool get persistsMedia => _media != null;

  List<ChatFailedMessage> takeEphemeralItems() {
    if (persistsMedia || items.isEmpty) return const [];
    final taken = List<ChatFailedMessage>.of(items);
    items.clear();
    return taken;
  }

  Future<void> load() => _ready = _load();

  Future<void> _load() async {
    if (directory == null ||
        !_numeric.hasMatch(uid) ||
        !_numeric.hasMatch(chat.id)) return;
    try {
      final root = await directory!();
      final kind = chat.group ? 'group' : (chat.request ? 'request' : 'direct');
      final base = '${root.path}/chat_outbox_v1/$uid/${kind}_${chat.id}';
      final index = File('$base.json');
      final media = Directory('${base}_media');
      final rows = await index.exists()
          ? jsonDecode(await index.readAsString()) as List
          : const [];
      final restored = <ChatFailedMessage>[];
      for (final row in rows) {
        try {
          restored.add(ChatFailedMessage.read(row as Map, media));
        } catch (_) {
          // Skip malformed records without accepting arbitrary filesystem paths.
        }
      }
      items
        ..clear()
        ..addAll(restored);
      _index = index;
      _media = media;
    } catch (_) {
      // Storage is optional. Never overwrite an unreadable index.
    }
  }

  Future<void> _writes = Future.value();
  Future<void> _save() => _writes = _writes.then((_) => _writeIndex());

  Future<void> updateError(ChatFailedMessage item, Object detail) async {
    if (!items.contains(item)) return;
    item.errorMessage = detail;
    await _save();
  }

  Future<void> _writeIndex() async {
    final index = _index;
    if (index == null) return;
    try {
      await index.parent.create(recursive: true);
      final temp = File('${index.path}.tmp');
      await temp.writeAsString(jsonEncode(items), flush: true);
      await temp.rename(index.path);
    } on FileSystemException {
      // Keep the live queue usable when storage is temporarily unavailable.
    }
  }

  Future<bool> stage(
    OriginalPostDraft draft,
    ({File file, String name})? file,
    ChatReplyRef? reply,
    bool atAll,
    Object detail, {
    bool requirePersistentMedia = false,
  }) async {
    try {
      await (_ready ?? load());
      if (requirePersistentMedia &&
          !persistsMedia &&
          (draft.photos.isNotEmpty || file != null)) {
        return false;
      }
      await add(ChatFailedMessage(
        text: draft.text.trim(),
        photoPaths: draft.photos.map((p) => p.path).toList(),
        filePath: file?.file.path,
        fileName: file?.name,
        reply: reply,
        atAll: atAll,
        errorMessage: detail,
      ));
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> add(ChatFailedMessage item) async {
    await (_ready ?? load());
    if (!_numeric.hasMatch(item.localId)) throw const FormatException();
    final media = _media;
    if (item.paths.isNotEmpty && media != null) {
      final copies = <String>[];
      try {
        await media.create(recursive: true);
        for (final path in item.paths) {
          final file = File(path);
          final name = file.uri.pathSegments.last;
          final stem = '${item.localId}-${copies.length}';
          final ext = name.split('.').last;
          final target = name.contains('.') ? '$stem.$ext' : stem;
          final safe = _mediaName.hasMatch(target) ? target : stem;
          copies.add('${media.path}/$safe');
          await file.copy(copies.last);
        }
      } catch (_) {
        for (final path in copies) {
          await deleteChatFileQuietly(File(path));
        }
        rethrow;
      }
      item.photoPaths = copies.take(item.photoPaths.length).toList();
      if (item.filePath != null) item.filePath = copies.last;
    }
    items.add(item);
    await _save();
  }

  Future<void> remove(ChatFailedMessage item) async {
    if (!items.remove(item)) return;
    await _save();
    for (final path in item.paths) {
      await deleteChatFileQuietly(File(path));
    }
  }

  Future<String?> resend(ChatFailedMessage item, ChatApi api,
      ChatRemoteApi? remote, bool Function() active) async {
    if (!active() || api.uid != uid || !items.contains(item)) return null;
    final reply = item.reply;
    if (item.filePath case final path?) {
      await sendChatPickedFile(
        api: api,
        chat: chat,
        remote: remote,
        file: (file: File(path), name: item.fileName!),
        text: item.text,
        replyTarget: reply,
      );
    } else if (item.photoPaths.isNotEmpty) {
      final photos = item.photoPaths.map((path) => File(path)).toList();
      final result = await sendChatPhotoBatch(
        api: api,
        chat: chat,
        remote: remote,
        drafts: null,
        sendingPhotos: photos,
        text: item.text,
        replyTarget: reply,
        initialDraft: OriginalPostDraft(text: item.text, photos: photos),
        isThreadCurrent: active,
        onBatchAdvanced: (remaining, consumed) {
          item.photoPaths = remaining.photos.map((file) => file.path).toList();
          item.text = '';
          if (consumed) item.reply = null;
        },
        onDiscardUnstoredPhoto: (file) async {
          await _save();
          await deleteChatFileQuietly(file);
        },
      );
      if (result == null) return null;
    } else {
      final id = await sendChatTextMessage(
        api: api,
        chat: chat,
        remote: remote,
        text: item.text,
        replyTarget: reply,
        atAll: item.atAll,
      );
      await remove(item);
      return id;
    }
    await remove(item);
    return null;
  }
}
