import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../feed/feed_data.dart';
import 'chat_api.dart';
import 'messages_api.dart';
import '../reading/reading_store.dart';

/// Private app storage. Cache keys contain only account and endpoint identifiers.
class MessageCache {
  MessageCache({Future<Directory> Function()? directory, this.reading})
      : _directory = directory ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _directory;
  final ReadingStore? reading;
  Future<void> _pending = Future.value();
  int _generation = 0;

  MessageSnapshot<MessageEntry> notifications(
          String uid, MessageKind kind, Enum category) =>
      MessageSnapshot._(this, uid, 'notice-${kind.name}-${category.name}',
          (item) => item.toCache(), MessageEntry.fromCache,
          merge: kind == MessageKind.comments ||
                  (category is MentionCategory && category.isComment)
              ? _mergeCommentNotifications
              : null);

  MessageSnapshot<ChatConversation> conversations(String uid, bool requests) =>
      MessageSnapshot._(this, uid, requests ? 'requests' : 'inbox',
          chatConversationToCache, chatConversationFromCache);

  MessageSnapshot<ChatMessage> thread(String uid, ChatConversation chat) =>
      MessageSnapshot._(
          this,
          uid,
          'chat-${chat.group ? 'group' : chat.request ? 'request' : 'direct'}-${chat.id}',
          chatMessageToCache,
          chatMessageFromCache);

  Future<Directory> _root() async =>
      Directory('${(await _directory()).path}/message-cache-v1');

  void invalidate() => _generation++;

  Future<void> clear({String? owner}) {
    invalidate();
    return _enqueue(() async {
      final root = await _root();
      if (owner != null && !RegExp(r'^[1-9]\d*$').hasMatch(owner)) {
        throw ArgumentError.value(owner, 'owner');
      }
      final folder = owner == null ? root : Directory('${root.path}/$owner');
      if (await folder.exists()) await folder.delete(recursive: true);
      if (owner == null) await reading?.clearCategory('messages');
    });
  }

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final operation = _pending.then((_) => action());
    _pending = operation.then<void>((_) {}, onError: (Object _) {});
    return operation;
  }
}

Iterable<MessageEntry> _mergeCommentNotifications(
    List<MessageEntry> incoming, List<MessageEntry> saved) {
  final previousById = {for (final entry in saved) entry.id: entry};
  final merged = <String, MessageEntry>{};
  for (final entry in incoming) {
    final previous = entry.previousIn(previousById, matchIncompleteActor: true);
    final updated =
        previous == null ? entry : entry.retainingDeletedContent(previous);
    final duplicate = updated.previousIn(merged);
    final result = duplicate == null
        ? updated
        : updated.retainingDeletedContent(duplicate);
    if (duplicate != null && duplicate.id != result.id)
      merged.remove(duplicate.id);
    merged[result.id] = result;
  }
  return merged.values;
}

class MessageSnapshot<T> {
  MessageSnapshot._(
      this._store, this._uid, this._key, this._encode, this._decode,
      {Iterable<T> Function(List<T>, List<T>)? merge})
      : _merge = merge,
        _generation = _store._generation;

  final MessageCache _store;
  final String _uid, _key;
  final Map<String, dynamic> Function(T) _encode;
  final T Function(Map<String, dynamic>) _decode;
  final Iterable<T> Function(List<T>, List<T>)? _merge;
  final int _generation;
  static const limit = 300;
  static const _maxBytes = 4 * 1024 * 1024;

  bool _valid(int? readingGeneration) =>
      _generation == _store._generation &&
      (_store.reading == null ||
          _store.reading!.isCurrent(_uid, readingGeneration!)) &&
      RegExp(r'^[1-9]\d*$').hasMatch(_uid) &&
      RegExp(r'^[a-zA-Z0-9-]+$').hasMatch(_key);

  Future<File> _file() async =>
      File('${(await _store._root()).path}/$_uid/$_key.json');

  Future<List<T>> read() {
    final generation = _store.reading?.generation;
    return _store._enqueue(() => _read(generation, migrate: true));
  }

  Future<List<T>> _read(int? generation, {required bool migrate}) async {
    try {
      if (!_valid(generation)) return [];
      final shared = _store.reading;
      if (shared != null) {
        final saved = await shared.loadSharedSnapshot(_uid, 'message:$_key');
        if (!_valid(generation)) return [];
        if (saved['rows'] is List)
          return (saved['rows'] as List)
              .take(limit)
              .map((row) => _decode(asMap(row)))
              .toList();
      }
      final file = await _file();
      if (!await file.exists() || await file.length() > _maxBytes) return [];
      final rows = jsonDecode(await file.readAsString());
      if (!_valid(generation) || rows is! List) return [];
      final decoded =
          rows.take(limit).map((row) => _decode(asMap(row))).toList();
      if (migrate && shared != null && shared.owner.value == _uid) {
        await shared.saveSharedSnapshot(
            _uid, 'message:$_key', {'rows': rows.take(limit).toList()},
            category: 'messages', expectedGeneration: generation);
        if (!_valid(generation)) return [];
        final verified = await shared.loadSharedSnapshot(_uid, 'message:$_key');
        if (verified['rows'] is List &&
            (verified['rows'] as List).length == decoded.length) {
          await file.delete();
          await shared.refreshStorage();
        }
      }
      return decoded;
    } catch (_) {
      return [];
    }
  }

  Future<void> write(Iterable<T> items) async {
    final generation = _store.reading?.generation;
    if (!_valid(generation)) return;
    final incoming = items.take(limit).toList();
    try {
      await _store._enqueue(() async {
        if (!_valid(generation)) return;
        final combine = _merge;
        final merged = combine == null
            ? incoming
            : combine(incoming, await _read(generation, migrate: false));
        if (!_valid(generation)) return;
        final rows = merged.map(_encode).toList();
        final file = await _file();
        if (!_valid(generation)) return;
        final encoded = jsonEncode(rows);
        if (utf8.encode(encoded).length > _maxBytes) return;
        if (_store.reading case final shared?) {
          await shared.saveSharedSnapshot(_uid, 'message:$_key', {'rows': rows},
              category: 'messages', expectedGeneration: generation);
          return;
        }
        await file.parent.create(recursive: true);
        final temporary = File('${file.path}.tmp');
        try {
          await temporary.writeAsString(encoded);
          if (_valid(generation)) await temporary.rename(file.path);
        } finally {
          if (await temporary.exists()) await temporary.delete();
        }
      });
    } catch (_) {
      // A local storage failure should not hide the online content.
    }
  }
}
