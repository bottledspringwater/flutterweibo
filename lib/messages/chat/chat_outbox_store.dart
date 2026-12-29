import 'dart:io';
import 'dart:math';

import '../../detail/original_post_draft.dart';
import '../../feed/feed_data.dart';
import '../../l10n/copy.dart';
import '../chat_api.dart';
import '../chat_remote_api.dart';
import 'chat_attachment_staging.dart';
import 'chat_outbox_disk.dart';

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
  ChatOutboxDisk? _disk;
  bool _indexBroken = false;
  Future<void>? _ready;

  bool get persistsMedia => _disk != null && !_indexBroken;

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
      final disk = _disk = ChatOutboxDisk(base);
      await disk.locked(() async => _sync(await _read(disk, [])));
      _indexBroken = false;
    } catch (_) {
      _indexBroken = true;
    }
  }

  Future<List<ChatFailedMessage>> _read(
      ChatOutboxDisk disk, List<ChatFailedMessage> delivered) async {
    final current = <ChatFailedMessage>[];
    for (final row in await disk.read()) {
      final ChatFailedMessage item;
      try {
        item = ChatFailedMessage.read(row as Map, disk.media);
      } catch (_) {
        // Never use an unvalidated id or filename for filesystem access.
        continue;
      }
      if (await disk.marker(item.localId).exists()) {
        delivered.add(item);
        continue;
      }
      if (item.photoPaths.isNotEmpty) {
        final remaining = <String>[];
        for (final path in item.photoPaths) {
          final file = File(path);
          final marker = disk.photoMarker(item.localId, file.uri.pathSegments.last);
          if (await file.exists() && !await marker.exists()) remaining.add(path);
        }
        if (remaining.isEmpty) {
          delivered.add(item);
          continue;
        }
        if (remaining.first != item.photoPaths.first) {
          item.text = '';
          item.reply = null;
        }
        item.photoPaths = remaining;
      }
      current.add(item);
    }
    return current;
  }

  // Keep object identity for the UI and any retry currently in flight.
  void _sync(List<ChatFailedMessage> rows, {ChatFailedMessage? preparing}) {
    final live = {for (final item in items) item.localId: item};
    items.clear();
    for (final row in rows) {
      final item = live[row.localId];
      if (item == null || identical(item, row)) {
        items.add(row);
      } else {
        if (!item.retrying || identical(item, preparing)) {
          item.text = row.text;
          item.photoPaths = row.photoPaths;
          item.reply = row.reply;
          item.errorMessage = row.errorMessage;
        }
        items.add(item);
      }
    }
  }

  Future<void> _commit(ChatOutboxDisk disk, List<ChatFailedMessage> rows,
      List<ChatFailedMessage> delivered) async {
    await disk.write(rows);
    _sync(rows);
    for (final old in delivered) {
      for (final path in old.paths) {
        await deleteChatFileQuietly(File(path));
      }
      if (old.photoPaths.isNotEmpty) await disk.clearPhotoMarkers(old.localId);
      await deleteChatFileQuietly(disk.marker(old.localId));
    }
  }

  Future<void> updateError(ChatFailedMessage item, Object detail) async {
    if (!items.contains(item)) return;
    item.errorMessage = detail;
    try {
      await _update(item, (row) => row.errorMessage = detail);
    } on FileSystemException {
      // The existing retry remains durable even if its error cannot be updated.
    }
  }

  Future<void> _update(
      ChatFailedMessage item, void Function(ChatFailedMessage) change) async {
    final disk = _disk;
    if (disk == null || _indexBroken) return;
    await disk.locked(() async {
      final delivered = <ChatFailedMessage>[];
      final rows = await _read(disk, delivered);
      final row = rows.where((e) => e.localId == item.localId).firstOrNull;
      if (row == null) return _sync(rows);
      change(row);
      await _commit(disk, rows, delivered);
    });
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
      if (requirePersistentMedia && !persistsMedia) {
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
    final disk = _disk;
    if (disk == null || _indexBroken) {
      items.add(item);
      return;
    }
    await disk.locked(() async {
      final delivered = <ChatFailedMessage>[];
      final rows = await _read(disk, delivered);
      if ([...rows, ...delivered].any((e) => e.localId == item.localId)) {
        _sync(rows);
        return;
      }
      final photos = item.photoPaths;
      final attachment = item.filePath;
      final copies = <String>[];
      try {
        if (item.paths.isNotEmpty) await disk.media.create(recursive: true);
        for (final path in item.paths) {
          final file = File(path);
          final name = file.uri.pathSegments.last;
          final stem = '${item.localId}-${copies.length}';
          final ext = name.split('.').last;
          final target = name.contains('.') ? '$stem.$ext' : stem;
          final safe = _mediaName.hasMatch(target) ? target : stem;
          final copy = File('${disk.media.path}/$safe');
          await copy.create(exclusive: true);
          copies.add(copy.path);
          await file.copy(copy.path);
        }
        item.photoPaths = copies.take(photos.length).toList();
        if (attachment != null) item.filePath = copies.last;
        await _commit(disk, [...rows, item], delivered);
      } catch (_) {
        item.photoPaths = photos;
        item.filePath = attachment;
        for (final path in copies) {
          await deleteChatFileQuietly(File(path));
        }
        rethrow;
      }
    });
  }

  Future<void> remove(ChatFailedMessage item, {bool delivered = false}) async {
    if (!items.contains(item)) return;
    final disk = _disk;
    if (disk == null || _indexBroken) {
      items.remove(item);
      for (final path in item.paths) {
        await deleteChatFileQuietly(File(path));
      }
      return;
    }
    await disk.locked(() async {
      final retired = <ChatFailedMessage>[];
      try {
        final rows = await _read(disk, retired);
        final index = rows.indexWhere((e) => e.localId == item.localId);
        if (index >= 0) retired.add(rows.removeAt(index));
        if (retired.isEmpty) return _sync(rows);
        await _commit(disk, rows, retired);
      } catch (_) {
        if (!delivered) rethrow;
        // The original index still owns its attachments until compaction.
        items.remove(item);
        try {
          await disk.markDelivered(item.localId);
        } on FileSystemException {/* Sent over network; disk is read-only. */}
      }
    });
  }

  static final _sending = <(String, String)>{};

  Future<String?> resend(ChatFailedMessage item, ChatApi api,
      ChatRemoteApi? remote, bool Function() active) async {
    if (!active() || api.uid != uid || !items.contains(item)) return null;
    final disk = _disk;
    if (disk == null || _indexBroken) return _send(item, api, remote, active);
    // A second open thread may still display a message already sent elsewhere.
    // Reserve just this id across the network call, never the whole disk queue.
    final key = (disk.index.absolute.path, item.localId);
    if (!_sending.add(key)) return null;
    try {
      await disk.locked(() async {
        _sync(await _read(disk, []), preparing: item);
      });
      if (!active() || api.uid != uid || !items.contains(item)) return null;
      return await _send(item, api, remote, active);
    } finally {
      _sending.remove(key);
    }
  }

  Future<String?> _send(ChatFailedMessage item, ChatApi api,
      ChatRemoteApi? remote, bool Function() active) async {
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
          await deleteChatFileQuietly(file);
          if (persistsMedia) {
            await _disk!.markPhotoDelivered(item.localId, file.uri.pathSegments.last);
          }
          if (item.photoPaths.isEmpty) {
            await remove(item, delivered: true);
            return;
          }
          await _update(item, (row) {
            row.photoPaths = item.photoPaths;
            row.text = item.text;
            row.reply = item.reply;
          });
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
      await remove(item, delivered: true);
      return id;
    }
    await remove(item, delivered: true);
    return null;
  }
}
