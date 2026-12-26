import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../feed/feed_data.dart';
import '../performance/background_work.dart';
import '../performance/fast_patterns.dart';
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
      if (owner != null && !isPositiveNumericId(owner)) {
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

Object? _decodeJson(String content) => jsonDecode(content);

(String, int) _encodeJson(Object? value) {
  final encoded = jsonEncode(value);
  return (encoded, utf8.encode(encoded).length);
}

typedef MessageSnapshotState<T> = ({List<T> items, bool contiguous});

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
  static const _largeRowCount = 80;
  static final _keyPattern = RegExp(r'^[a-zA-Z0-9-]+$');

  bool _valid(int? readingGeneration) =>
      _generation == _store._generation &&
      (_store.reading == null ||
          _store.reading!.isCurrent(_uid, readingGeneration!)) &&
      isPositiveNumericId(_uid) &&
      _keyPattern.hasMatch(_key);

  Future<File> _file() async =>
      File('${(await _store._root()).path}/$_uid/$_key.json');

  Future<List<T>> read() async => (await readState()).items;

  Future<MessageSnapshotState<T>> readState() {
    final generation = _store.reading?.generation;
    return _store._enqueue(() => _readState(generation, migrate: true));
  }

  Future<MessageSnapshotState<T>> _readState(int? generation,
      {required bool migrate}) async {
    final empty = (items: <T>[], contiguous: false);
    List<T> decode(List rows) =>
        rows.take(limit).map((row) => _decode(asMap(row))).toList();
    try {
      if (!_valid(generation)) return empty;
      final shared = _store.reading;
      if (shared != null) {
        final saved = await shared.loadSharedSnapshot(_uid, 'message:$_key');
        if (!_valid(generation)) return empty;
        if (saved['rows'] case final List rows) {
          return (items: decode(rows), contiguous: saved['contiguous'] == true);
        }
      }
      final file = await _file();
      if (!await file.exists() || await file.length() > _maxBytes) return empty;
      final content = await file.readAsString();
      final json = await decodeInBackground(content, _decodeJson,
          large: content.length >= largeJsonThreshold);
      final rows = json is Map ? json['rows'] : json;
      final contiguous = json is Map && json['contiguous'] == true;
      if (!_valid(generation) || rows is! List) return empty;
      final decoded = decode(rows);
      if (migrate && shared != null && shared.owner.value == _uid) {
        await shared.saveSharedSnapshot(
            _uid,
            'message:$_key',
            {
              'rows': rows.take(limit).toList(),
              if (contiguous) 'contiguous': true
            },
            category: 'messages',
            expectedGeneration: generation);
        if (!_valid(generation)) return empty;
        final verified = await shared.loadSharedSnapshot(_uid, 'message:$_key');
        if (verified['rows'] is List &&
            (verified['contiguous'] == true) == contiguous &&
            (verified['rows'] as List).length == decoded.length) {
          await file.delete();
          await shared.refreshStorage();
        }
      }
      return (items: decoded, contiguous: contiguous);
    } catch (_) {
      return empty;
    }
  }

  Future<void> write(Iterable<T> items, {bool contiguous = false}) async {
    final generation = _store.reading?.generation;
    if (!_valid(generation)) return;
    final incoming = items.take(limit).toList();
    try {
      await _store._enqueue(() async {
        if (!_valid(generation)) return;
        final combine = _merge;
        final merged = combine == null
            ? incoming
            : combine(
                incoming, (await _readState(generation, migrate: false)).items);
        if (!_valid(generation)) return;
        final rows = merged.map(_encode).toList();
        final file = await _file();
        if (!_valid(generation)) return;
        final state = <String, dynamic>{
          'rows': rows,
          if (contiguous) 'contiguous': true
        };
        final (encoded, byteLength) = await decodeInBackground(
            contiguous ? state : rows, _encodeJson,
            large: rows.length >= _largeRowCount);
        if (byteLength > _maxBytes) return;
        if (!_valid(generation)) return;
        if (_store.reading case final shared?) {
          await shared.saveSharedSnapshot(_uid, 'message:$_key', state,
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
