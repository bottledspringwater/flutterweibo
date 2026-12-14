import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutterweibo/detail/original_post_draft.dart';
import 'package:flutterweibo/messages/chat_api.dart';
import 'package:flutterweibo/messages/chat_draft_store.dart';

ChatConversation _chat(String id, {bool group = false, bool request = false}) =>
    (
      id: id,
      group: group,
      request: request,
      title: 'Conversation',
      preview: '',
      unread: 0,
      avatar: null,
      ext: null,
    );

class _ControlledStorage extends FlutterSecureStorage {
  Completer<void>? writeGate;
  Completer<void>? writeStarted;
  bool failWrite = false;

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    final gate = writeGate;
    writeGate = null;
    if (gate != null) {
      writeStarted?.complete();
      await gate.future;
    }
    if (failWrite) throw StateError('Storage unavailable');
    await super.write(key: key, value: value);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
  late Directory support;
  late XFile picked;
  late _ControlledStorage storage;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    storage = _ControlledStorage();
    support = await Directory.systemTemp.createTemp('chat-drafts-');
    final source = File('${support.path}/picked.png');
    await source.writeAsBytes([0x89, 0x50, 0x4e, 0x47, 13, 10, 26, 10, 1, 2]);
    picked = XFile(source.path);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathChannel, (_) async => support.path);
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathChannel, null);
    await support.delete(recursive: true);
  });

  test('reopening and a new storage instance restore original text and photo',
      () async {
    final store = ChatDraftStore(storage, '7', _chat('12'));
    final photo = await store.savePhoto(picked);
    await store.save(OriginalPostDraft(text: '未发出的正文', photos: [photo]));
    await File(picked.path).delete();

    final reopened = await ChatDraftStore(storage, '7', _chat('12')).load();
    final restarted =
        await ChatDraftStore(const FlutterSecureStorage(), '7', _chat('12'))
            .load();
    expect(reopened.text, '未发出的正文');
    expect(restarted.text, reopened.text);
    expect(restarted.photos.single.path, photo.path);
    expect(await restarted.photos.single.readAsBytes(),
        [0x89, 0x50, 0x4e, 0x47, 13, 10, 26, 10, 1, 2]);
  });

  test('account target direct group and request drafts remain isolated',
      () async {
    final stores = [
      ChatDraftStore(storage, '7', _chat('12')),
      ChatDraftStore(storage, '8', _chat('12')),
      ChatDraftStore(storage, '7', _chat('13')),
      ChatDraftStore(storage, '7', _chat('12', group: true)),
      ChatDraftStore(storage, '7', _chat('12', request: true)),
    ];
    final paths = <String>{};
    for (var i = 0; i < stores.length; i++) {
      final photo = await stores[i].savePhoto(picked);
      paths.add(photo.parent.path);
      await stores[i]
          .save(OriginalPostDraft(text: 'Draft $i', photos: [photo]));
    }
    expect(paths, hasLength(5));
    await stores.first.save(const OriginalPostDraft());
    for (var i = 1; i < stores.length; i++) {
      final draft = await stores[i].load();
      expect(draft.text, 'Draft $i');
      expect(await draft.photos.single.exists(), isTrue);
    }
  });

  test('successful clear prunes managed photos and preserves other files',
      () async {
    final store = ChatDraftStore(storage, '7', _chat('12'));
    final photo = await store.savePhoto(picked);
    final unrelated = File('${photo.parent.path}/notes.txt');
    await unrelated.writeAsString('Keep');
    await store.save(OriginalPostDraft(text: 'Sent', photos: [photo]));
    await store.save(const OriginalPostDraft());
    final draft = await ChatDraftStore(storage, '7', _chat('12')).load();
    expect(draft.hasContent, isFalse);
    expect(await photo.exists(), isFalse);
    expect(await unrelated.readAsString(), 'Keep');
  });

  test('storage failure retains the previous draft and photo then allows retry',
      () async {
    final store = ChatDraftStore(storage, '7', _chat('12'));
    final oldPhoto = await store.savePhoto(picked);
    await store.save(OriginalPostDraft(text: 'Old', photos: [oldPhoto]));
    final replacement = await store.savePhoto(picked);
    storage.failWrite = true;
    await expectLater(
        store.save(OriginalPostDraft(text: 'New', photos: [replacement])),
        throwsStateError);
    final restored = await ChatDraftStore(storage, '7', _chat('12')).load();
    expect(restored.text, 'Old');
    expect(restored.photos.single.path, oldPhoto.path);
    expect(await oldPhoto.exists(), isTrue);
    expect(await replacement.exists(), isTrue);
    storage.failWrite = false;
    await store.save(OriginalPostDraft(text: 'New', photos: [replacement]));
    expect((await store.load()).text, 'New');
    expect(await oldPhoto.exists(), isFalse);
    expect(await replacement.exists(), isTrue);
  });

  test('overlapping saves and reopen serialize without pruning a newer photo',
      () async {
    final first = ChatDraftStore(storage, '7', _chat('12'));
    final oldPhoto = await first.savePhoto(picked);
    await first.save(OriginalPostDraft(text: 'Old', photos: [oldPhoto]));
    final nextPhoto = await first.savePhoto(picked);
    final gate = Completer<void>();
    storage.writeGate = gate;
    storage.writeStarted = Completer<void>();
    final clear = first.save(const OriginalPostDraft());
    await storage.writeStarted!.future;
    final reopened = ChatDraftStore(storage, '7', _chat('12'));
    final saveNew = reopened.save(
        OriginalPostDraft(text: 'Typed after reopen', photos: [nextPhoto]));
    final loadNew = ChatDraftStore(storage, '7', _chat('12')).load();
    gate.complete();
    await clear;
    await saveNew;
    final restored = await loadNew;
    expect(restored.text, 'Typed after reopen');
    expect(restored.photos.single.path, nextPhoto.path);
    expect(await nextPhoto.exists(), isTrue);
    expect(await oldPhoto.exists(), isFalse);
  });

  test('a pending save is observed by load on another instance', () async {
    final store = ChatDraftStore(storage, '7', _chat('12'));
    await store.save(const OriginalPostDraft(text: 'Before'));
    final gate = Completer<void>();
    storage.writeGate = gate;
    storage.writeStarted = Completer<void>();
    final save = store.save(const OriginalPostDraft(text: 'After'));
    await storage.writeStarted!.future;
    final read = ChatDraftStore(storage, '7', _chat('12')).load();
    gate.complete();
    await save;
    expect((await read).text, 'After');
  });

  test('invalid account or conversation IDs are rejected at runtime', () {
    for (final invalid in ['', '0', '-1', '../12', '1/2', '12a']) {
      expect(() => ChatDraftStore(storage, invalid, _chat('12')),
          throwsArgumentError);
      expect(() => ChatDraftStore(storage, '7', _chat(invalid)),
          throwsArgumentError);
    }
  });

  test('multiple or foreign photos cannot overwrite an existing draft',
      () async {
    final store = ChatDraftStore(storage, '7', _chat('12'));
    final photo = await store.savePhoto(picked);
    await store.save(OriginalPostDraft(text: 'Keep', photos: [photo]));
    final foreign =
        await ChatDraftStore(storage, '8', _chat('12')).savePhoto(picked);
    await expectLater(store.save(OriginalPostDraft(photos: [photo, foreign])),
        throwsArgumentError);
    await expectLater(
        store.save(OriginalPostDraft(photos: [foreign])), throwsArgumentError);
    expect((await store.load()).text, 'Keep');
    expect(await photo.exists(), isTrue);
    expect(await foreign.exists(), isTrue);
  });

  test('persistent file restores after restart and original source removal',
      () async {
    final store = ChatDraftStore(storage, '7', _chat('12'));
    final saved =
        await store.stageFile(File(picked.path), '../folder\\语音\r\n 原声.AMR');
    expect(saved.name, '语音 原声.AMR');
    expect(saved.file.path, isNot(picked.path));
    await File(picked.path).delete();
    final restored =
        await ChatDraftStore(const FlutterSecureStorage(), '7', _chat('12'))
            .loadFile();
    expect(restored!.file.path, saved.file.path);
    expect(restored.name, '语音 原声.AMR');
    expect(await restored.file.readAsBytes(),
        [0x89, 0x50, 0x4e, 0x47, 13, 10, 26, 10, 1, 2]);
  });

  test('persistent files are isolated by account target and conversation kind',
      () async {
    final stores = [
      ChatDraftStore(storage, '7', _chat('12')),
      ChatDraftStore(storage, '8', _chat('12')),
      ChatDraftStore(storage, '7', _chat('13')),
      ChatDraftStore(storage, '7', _chat('12', group: true)),
      ChatDraftStore(storage, '7', _chat('12', request: true)),
    ];
    final paths = <String>{};
    for (var i = 0; i < stores.length; i++) {
      final saved = await stores[i].stageFile(File(picked.path), 'File $i.mp4');
      paths.add(saved.file.parent.path);
    }
    expect(paths, hasLength(5));
    await stores.first.clearFile();
    expect(await stores.first.loadFile(), isNull);
    for (var i = 1; i < stores.length; i++) {
      final restored = await stores[i].loadFile();
      expect(restored!.name, 'File $i.mp4');
      expect(await restored.file.exists(), isTrue);
    }
  });

  test('file replacement and clear preserve source photos and unrelated files',
      () async {
    final store = ChatDraftStore(storage, '7', _chat('12'));
    final photo = await store.savePhoto(picked);
    await store.save(OriginalPostDraft(text: 'Keep text', photos: [photo]));
    final old = await store.stageFile(File(picked.path), 'old.zip');
    final next = await store.stageFile(File(picked.path), 'new.zip');
    expect(await old.file.exists(), isFalse);
    final unrelated = File('${next.file.parent.path}/notes.txt');
    await unrelated.writeAsString('Keep');
    await store.save(const OriginalPostDraft(text: 'Keep text'));
    expect(await next.file.exists(), isTrue);
    await store.clearFile();
    expect(await store.loadFile(), isNull);
    expect(await next.file.exists(), isFalse);
    expect((await store.load()).text, 'Keep text');
    expect(await unrelated.readAsString(), 'Keep');
    expect(await File(picked.path).exists(), isTrue);
  });

  test('failed file metadata writes preserve previous file and allow retry',
      () async {
    final store = ChatDraftStore(storage, '7', _chat('12'));
    final old = await store.stageFile(File(picked.path), 'old.pdf');
    storage.failWrite = true;
    await expectLater(
        store.stageFile(File(picked.path), 'new.pdf'), throwsStateError);
    await expectLater(store.clearFile(), throwsStateError);
    final restored = await ChatDraftStore(storage, '7', _chat('12')).loadFile();
    expect(restored!.name, 'old.pdf');
    expect(restored.file.path, old.file.path);
    expect(await old.file.exists(), isTrue);
    storage.failWrite = false;
    await store.clearFile();
    expect(await store.loadFile(), isNull);
    expect(await old.file.exists(), isFalse);
    expect(await File(picked.path).exists(), isTrue);
  });

  test('file load and clear await pending writes across reopened instances',
      () async {
    final store = ChatDraftStore(storage, '7', _chat('12'));
    final old = await store.stageFile(File(picked.path), 'old.mp4');
    final gate = Completer<void>();
    storage.writeGate = gate;
    storage.writeStarted = Completer<void>();
    final stage = store.stageFile(File(picked.path), 'new.mp4');
    await storage.writeStarted!.future;
    final read = ChatDraftStore(storage, '7', _chat('12')).loadFile();
    final clear = ChatDraftStore(storage, '7', _chat('12')).clearFile();
    gate.complete();
    final next = await stage;
    final restored = await read;
    expect(restored!.name, 'new.mp4');
    expect(restored.file.path, next.file.path);
    await clear;
    expect(await store.loadFile(), isNull);
    expect(await old.file.exists(), isFalse);
    expect(await next.file.exists(), isFalse);
  });

  test('empty and oversized file sources do not overwrite pending attachment',
      () async {
    final store = ChatDraftStore(storage, '7', _chat('12'));
    final old = await store.stageFile(File(picked.path), 'keep.dat');
    final empty = File('${support.path}/empty');
    await empty.writeAsBytes([]);
    final huge = File('${support.path}/huge');
    final handle = await huge.open(mode: FileMode.write);
    await handle.truncate(100 * 1024 * 1024 + 1);
    await handle.close();
    for (final invalid in [empty, huge, File('${support.path}/missing')]) {
      await expectLater(store.stageFile(invalid, 'bad.dat'),
          throwsA(isA<PlatformException>()));
    }
    expect((await store.loadFile())!.file.path, old.file.path);
    expect(await old.file.exists(), isTrue);
  });

  test('file metadata cannot expose foreign paths or follow managed symlinks',
      () async {
    final store = ChatDraftStore(storage, '7', _chat('12'));
    const key = 'weibo.drafts.chat_direct_12.7.file.v1';
    await storage.write(
        key: key, value: '{"file":"../../picked.png","name":"picked.png"}');
    await expectLater(store.loadFile(), throwsA(isA<PlatformException>()));
    await store.clearFile();
    expect(await File(picked.path).exists(), isTrue);
    final saved = await store.stageFile(File(picked.path), 'safe.bin');
    await saved.file.delete();
    await Link(saved.file.path).create(picked.path);
    await expectLater(store.loadFile(), throwsA(isA<PlatformException>()));
    await store.clearFile();
    expect(await File(picked.path).exists(), isTrue);
  });

  test('confirmed send clears matching draft but preserves a reopened edit',
      () async {
    final store = ChatDraftStore(storage, '7', _chat('12'));
    final file = await store.stageFile(File(picked.path), 'voice.amr');
    const sent = OriginalPostDraft(text: '待发送');
    await store.save(sent);
    await ChatDraftStore(storage, '7', _chat('12'))
        .save(const OriginalPostDraft(text: '新内容'));
    await store.clearAfterSend(sent, expectedFile: file);
    expect((await store.load()).text, '新内容');
    expect((await store.loadFile())!.file.path, file.file.path);
    await store.clearAfterSend(const OriginalPostDraft(text: '新内容'),
        expectedFile: file);
    expect((await store.load()).text, isEmpty);
    expect(await store.loadFile(), isNull);
    expect(await file.file.exists(), isFalse);
  });

  test('discarding an unadopted photo preserves the saved active photo',
      () async {
    final store = ChatDraftStore(storage, '7', _chat('12'));
    final active = await store.savePhoto(picked);
    await store.save(OriginalPostDraft(photos: [active]));
    final rejected = await store.savePhoto(picked);
    await store.discardPhoto(rejected);
    expect(await rejected.exists(), isFalse);
    await store.discardPhoto(active);
    expect(await active.exists(), isTrue);
    expect((await store.load()).photos.single.path, active.path);
  });

  test('picker ownership markers do not cross account or target', () async {
    final direct = ChatDraftStore(storage, '7', _chat('12'));
    final other = ChatDraftStore(storage, '8', _chat('12'));
    final group = ChatDraftStore(storage, '7', _chat('12', group: true));
    await direct.preparePicker();
    await group.preparePicker();
    await other.finishPicker();
    // A different account must not discard the original pending selection.
    expect(await storage.read(key: 'weibo.drafts.chat_direct_12.picker_owner'),
        '7');
    await direct.finishPicker();
    expect(await storage.read(key: 'weibo.drafts.chat_direct_12.picker_owner'),
        isNull);
    expect(await storage.read(key: 'weibo.drafts.chat_group_12.picker_owner'),
        '7');
    expect(await group.recoverPicker(ImagePicker()), isEmpty);
  });
}
