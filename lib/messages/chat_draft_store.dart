import 'dart:io';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/services.dart';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../detail/original_post_draft.dart';
import 'chat_api.dart';

/// Match the nine-photo composer limit so recovery never restores an unsendable batch.
class ChatDraftStore {
  ChatDraftStore(this.storage, this.uid, ChatConversation chat)
      : scope = _scope(uid, chat) {
    _store = OriginalPostDraftStore(storage, uid, scope: scope);
  }

  final FlutterSecureStorage storage;
  final String uid;
  final String scope;
  late final OriginalPostDraftStore _store;
  static final _id = RegExp(r'^[1-9][0-9]{0,99}$');
  static final _photoName = RegExp(r'^photo-[0-9a-f]{24}\.[a-z]+$');
  static final _states = Expando<Map<String, _DraftQueue>>();

  _DraftQueue get _queue => _queueFor('$uid/$scope');

  _DraftQueue _queueFor(String key) =>
      (_states[storage] ??= <String, _DraftQueue>{})
          .putIfAbsent(key, _DraftQueue.new);

  Future<T> _serial<T>(Future<T> Function() operation, {_DraftQueue? queue}) {
    final state = queue ?? _queue;
    final result = state.tail.then((_) => operation());
    // A rejected write must reach its caller without poisoning later reads or
    // retries. Keep this shared by reopened instances until storage is released.
    state.tail =
        result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  static String _scope(String uid, ChatConversation chat) {
    if (!_id.hasMatch(uid)) throw ArgumentError.value(uid, 'uid');
    if (!_id.hasMatch(chat.id)) throw ArgumentError.value(chat.id, 'chat.id');
    final kind = chat.group ? 'group' : (chat.request ? 'request' : 'direct');
    return 'chat_${kind}_${chat.id}';
  }

  Future<Directory> _directory() async {
    final support = await getApplicationSupportDirectory();
    return Directory('${support.path}/$scope-post-drafts/$uid');
  }

  Future<OriginalPostDraft> load() => _serial(() async {
        final draft = await _store.load();
        return draft.copyWith(photos: draft.photos.take(9).toList());
      });

  Future<void> save(OriginalPostDraft draft) {
    final snapshot = draft.copyWith(photos: List.of(draft.photos));
    return _serial(() async {
      if (snapshot.photos.length > 9) {
        throw ArgumentError('At most nine chat photos');
      }
      final directory = await _directory();
      for (final photo in snapshot.photos) {
        final name = photo.uri.pathSegments.last;
        if (!_photoName.hasMatch(name) ||
            photo.absolute.path !=
                File('${directory.path}/$name').absolute.path) {
          throw ArgumentError('Photo belongs to another draft');
        }
      }
      await _store.save(snapshot);
      for (final photo in snapshot.photos) {
        _queue.staged.remove(photo.path);
      }
      // A newer selection may already have been staged while this older
      // snapshot was waiting to save. Preserve it until its metadata commits.
      await _store.prune(snapshot.copyWith(photos: [
        ...snapshot.photos,
        ..._queue.staged.values,
      ]));
    });
  }

  Future<File> savePhoto(XFile picked) => _serial(() async {
        final photo = await _store.savePhoto(picked, preserveOriginal: true);
        _queue.staged[photo.path] = photo;
        return photo;
      });
  Future<void> discardPhoto(File photo) => _serial(() async {
        if (!_queue.staged.containsKey(photo.path)) return;
        final active = await _store.load();
        if (active.photos.any((p) => p.path == photo.path)) return;
        _queue.staged.remove(photo.path);
        if (await photo.exists()) await photo.delete();
      });

  String get _fileKey => 'weibo.drafts.$scope.$uid.file.v1';
  static final _attachmentName =
      RegExp(r'^attachment-[0-9a-f]{24}\.[a-z0-9]{1,12}$');
  static final _controlChars = RegExp(r'[\x00-\x1f\x7f]');
  static final _extensionPattern = RegExp(r'^[a-z0-9]{1,12}$');
  static final _random = Random.secure();
  Future<({File file, String name})?> _readFile() async {
    final value = await storage.read(key: _fileKey);
    if (value == null) return null;
    try {
      final json = jsonDecode(value);
      if (json is! Map ||
          json['file'] is! String ||
          json['name'] is! String ||
          !_attachmentName.hasMatch(json['file'] as String))
        throw const FormatException();
      final file = File('${(await _directory()).path}/${json['file']}');
      if (await FileSystemEntity.type(file.path, followLinks: false) !=
              FileSystemEntityType.file ||
          await file.length() == 0 ||
          await file.length() > 100 * 1024 * 1024)
        throw const FormatException();
      return (file: file, name: json['name'] as String);
    } catch (_) {
      throw PlatformException(code: 'invalid_document');
    }
  }

  Future<({File file, String name})?> loadFile() => _serial(_readFile);
  Future<void> _pruneAttachments(String? keep) async {
    final directory = await _directory();
    if (!await directory.exists()) return;
    await for (final entry in directory.list(followLinks: false)) {
      if (_attachmentName.hasMatch(entry.uri.pathSegments.last) &&
          entry.path != keep) {
        try {
          await entry.delete();
        } on FileSystemException {/* Retry on the next save. */}
      }
    }
  }

  Future<({File file, String name})> stageFile(File source, String name) =>
      _serial(() async {
        if (await FileSystemEntity.type(source.path, followLinks: false) !=
                FileSystemEntityType.file ||
            await source.length() == 0 ||
            await source.length() > 100 * 1024 * 1024) {
          throw PlatformException(code: 'invalid_document');
        }
        final clean = name
            .replaceAll('\\', '/')
            .split('/')
            .last
            .replaceAll(_controlChars, '')
            .trim();
        final display = clean.isEmpty || clean == '.' || clean == '..'
            ? 'attachment'
            : clean;
        final rawExtension = display.split('.').last.toLowerCase();
        final extension = _extensionPattern.hasMatch(rawExtension)
            ? rawExtension
            : 'bin';
        final id = List.generate(12,
                (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'))
            .join();
        final directory = await _directory();
        await directory.create(recursive: true);
        final file = File('${directory.path}/attachment-$id.$extension');
        try {
          await source.copy(file.path);
          if (await file.length() == 0 ||
              await file.length() > 100 * 1024 * 1024)
            throw PlatformException(code: 'invalid_document');
          await storage.write(
              key: _fileKey,
              value: jsonEncode(
                  {'file': file.uri.pathSegments.last, 'name': display}));
        } catch (_) {
          if (await file.exists()) await file.delete();
          rethrow;
        }
        await _pruneAttachments(file.path);
        return (file: file, name: display);
      });
  Future<void> clearFile() => _serial(() async {
        await storage.write(key: _fileKey, value: null);
        await _pruneAttachments(null);
      });
  // Advance a partially delivered batch only if another page hasn't edited it.
  Future<bool> advanceBatch(
          OriginalPostDraft expected, OriginalPostDraft remaining) =>
      _serial(() async {
        final current = await _store.load();
        if (current.text != expected.text ||
            current.photos.map((p) => p.path).join('\n') !=
                expected.photos.map((p) => p.path).join('\n') ||
            await _readFile() != null) return false;
        await _store.save(remaining);
        await _store.prune(remaining
            .copyWith(photos: [...remaining.photos, ..._queue.staged.values]));
        return true;
      });

  Future<void> clearAfterSend(OriginalPostDraft expected,
          {({File file, String name})? expectedFile}) =>
      _serial(() async {
        final current = await _store.load(), file = await _readFile();
        if (current.text != expected.text ||
            current.photos.map((p) => p.path).join('\n') !=
                expected.photos.map((p) => p.path).join('\n') ||
            file?.file.path != expectedFile?.file.path ||
            file?.name != expectedFile?.name) return;
        final oldFile = await storage.read(key: _fileKey);
        try {
          await _store.save(const OriginalPostDraft());
          await storage.write(key: _fileKey, value: null);
        } catch (_) {
          // The storage has no cross-key transaction; retain bytes and attempt to
          // restore both snapshots if clearing one metadata key fails.
          try {
            await _store.save(current);
          } catch (_) {}
          try {
            await storage.write(key: _fileKey, value: oldFile);
          } catch (_) {}
          rethrow;
        }
        await _store.prune(const OriginalPostDraft());
        await _pruneAttachments(null);
      });

  String get _pickerOwnerKey => 'weibo.drafts.$scope.picker_owner';
  _DraftQueue get _pickerQueue => _queueFor('picker/$scope');

  Future<void> preparePicker() =>
      _serial(_store.preparePicker, queue: _pickerQueue);

  Future<void> finishPicker() => _serial(() async {
        if (await storage.read(key: _pickerOwnerKey) == uid) {
          await _store.finishPicker();
        }
      }, queue: _pickerQueue);

  Future<List<XFile>> recoverPicker(ImagePicker picker) =>
      _serial(() async => (await _store.recoverPicker(picker)).take(9).toList(),
          queue: _pickerQueue);
}

class _DraftQueue {
  Future<void> tail = Future.value();
  final staged = <String, File>{};
}
