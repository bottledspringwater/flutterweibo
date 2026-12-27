import 'dart:async';
import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../detail/original_post_draft.dart';
import '../../emoji/safe_emoji_text.dart';
import '../../feed/feed_data.dart';
import '../../l10n/ui_text.dart';
import '../../session/app_mutation_bus.dart';
import '../chat_api.dart';
import '../chat_draft_store.dart';
import '../chat_files.dart';
import '../chat_links.dart';
import '../chat_remote_api.dart';
import '../chat_voice_recorder.dart';
import '../message_cache.dart';
import 'chat_attachment_staging.dart';
import 'chat_outbox_store.dart';
import 'chat_shared_helpers.dart';

abstract interface class ChatThreadConfig {
  ChatApi get api;
  ChatConversation get chat;
  MessageCache? get cache;
  ChatDraftStore? get drafts;
  ChatRemoteApi? get remote;
  ImagePicker? get picker;
  Future<void> Function()? get onOpenSession;
  Future<bool> Function()? get onRenewWebIm;
  Future<void> Function()? get onReverifyWebIm;
}

/// Effects are dispatched only while the owning page is attached.
abstract interface class ChatThreadEffects {
  void startMessageSync(VoidCallback sync);
  Future<bool> confirmHistory();
  void onThreadChanged();
  void clearPreviews();
  void forgetLink(ChatLink link);
  void onSent();
  void onReacted();
  void onRecalled();
  void onReplyUnavailable();
  void onAttachmentSentWithReply();
  void onActionError(Object error);
}

/// Draft lifetime and delivery are coupled: a completed send must clean the
/// original account's draft even if its page has already been disposed.
abstract class ChatThreadActions extends ChangeNotifier {
  ChatThreadActions(this.config, this.effects);
  ChatThreadConfig config;
  final ChatThreadEffects effects;
  bool _disposed = false;
  bool get mounted => !_disposed;
  @protected
  void change(VoidCallback update) {
    update();
    if (!_disposed) notifyListeners();
  }

  ChatOutboxStore get outbox;
  bool get loading;
  Future<void> refreshAfterSend();
  void startThreadSync();
  bool sending = false;
  bool retryingOutbox = false;
  bool get _sendingDraft => sending && !retryingOutbox;
  Object? sendError;
  int threadRevision = 0;
  (ChatApi, String, bool, bool, int) get threadIdentity => (
        config.api,
        config.chat.id,
        config.chat.group,
        config.chat.request,
        threadRevision
      );
  (ChatApi, String, bool, bool, int)? connectedThread;
  bool get serviceConnected => connectedThread == threadIdentity && current;
  bool get explicitHistory =>
      config.chat.requiresExplicitHistoryRead && !serviceConnected;
  final input = EmojiSafeTextEditingController();
  final inputFocus = FocusNode();
  Timer? _draftTimer;
  AppLifecycleListener? _draftLifecycle;
  int _draftRevision = 0;
  int _photoRevision = 0;
  Future<void> _draftRestoration = Future<void>.value();
  bool _restoringDraft = false;
  bool draftReady = false;
  OriginalPostDraft? _loadedDraft;

  Future<void> _restoreDraft() async {
    final store = config.drafts;
    if (store == null) return;
    final revision = _draftRevision;
    try {
      final saved = await store.load();
      _loadedDraft = saved;
      final savedFile = await store.loadFile();
      if (!mounted || !current) return;
      _restoringDraft = true;
      if (revision == _draftRevision) input.text = saved.text;
      if (_photoRevision == 0) {
        change(() {
          photos = saved.photos.isEmpty ? const [] : List.of(saved.photos);
          pickedFile = savedFile;
        });
      }
    } catch (_) {
      if (mounted) change(() => sendError = Copy.chatDraftSaveFailed);
    } finally {
      _restoringDraft = false;
    }
  }

  void _cancelDraftTimer() {
    _draftTimer?.cancel();
    _draftTimer = null;
  }

  void _draftChanged() {
    if (_restoringDraft || sending || !current) return;
    if (_allToken != null && !input.text.contains(_allToken!)) {
      pendingAtAll = false;
    }
    _draftRevision++;
    _cancelDraftTimer();
    _draftTimer = Timer(
      const Duration(milliseconds: 300),
      () => unawaited(_persistDraft()),
    );
  }

  Future<void> _persistDraft() async {
    final store = config.drafts;
    if (store == null) return;
    final thread = threadIdentity;
    await _draftRestoration;
    if (!mounted || _sendingDraft || !current || threadIdentity != thread)
      return;
    final draft = OriginalPostDraft(
      text: input.text,
      photos: photos.isEmpty ? const [] : List.of(photos),
    );
    try {
      await store.save(draft);
    } catch (_) {
      if (mounted) change(() => sendError = Copy.chatDraftSaveFailed);
    }
  }

  List<File> photos = const [];
  File? get photo => photos.firstOrNull;
  set photo(File? value) => photos = value == null ? const [] : [value];

  bool pendingAtAll = false;
  String? _allToken;
  void markAtAll([String? name]) {
    _allToken = name == null ? null : '@$name';
    pendingAtAll = true;
  }

  void insertMention(String name) {
    if (!mounted || sending || !current || name.trim().isEmpty) return;
    final selection = input.selection;
    final start = selection.isValid ? selection.start : input.text.length;
    final end = selection.isValid ? selection.end : start;
    final mention = '@${name.trim()} ';
    input.value = TextEditingValue(
        text: input.text.replaceRange(start, end, mention),
        selection: TextSelection.collapsed(offset: start + mention.length));
    if (!_disposed) notifyListeners();
    inputFocus.requestFocus();
  }

  ({File file, String name})? pickedFile;
  Future<void> pickFile() async {
    if (sending || picking || !draftReady || !current) return;
    change(() {
      picking = true;
      sendError = null;
    });
    ({File file, String name})? picked;
    try {
      picked = await ChatFiles.pick();
      if (picked == null || !mounted || !current) return;
      final store = config.drafts;
      final next = store == null
          ? picked
          : await store.stageFile(picked.file, picked.name);
      if (!mounted || !current) return;
      final oldPhotos = photos, oldFile = pickedFile;
      _photoRevision++;
      change(() {
        pickedFile = next;
        photo = null;
      });
      _draftChanged();
      await _discardPhotos(oldPhotos);
      if (store == null && oldFile != null) await oldFile.file.delete();
      if (store == null) picked = null;
    } catch (_) {
      if (mounted) change(() => sendError = Copy.composerPhotoPickFailed);
    } finally {
      await deleteChatFileQuietly(picked?.file);
      if (mounted) change(() => picking = false);
    }
  }

  bool get canRecord =>
      draftReady &&
      !loading &&
      !sending &&
      !picking &&
      photo == null &&
      pickedFile == null &&
      current &&
      config.api.sendFile != null;

  Future<void> sendVoice(File file) async {
    var retained = false;
    if (!canRecord) {
      await deleteChatRecording(file);
      return;
    }
    final thread = threadIdentity;
    final drafts = config.drafts;
    change(() {
      picking = true;
      sendError = null;
    });
    try {
      final name = 'voice-${DateTime.now().millisecondsSinceEpoch}.m4a';
      final staged = drafts == null
          ? (file: file, name: name)
          : await drafts.stageFile(file, name);
      if (!mounted || !current || threadIdentity != thread) return;
      retained = drafts == null;
      _photoRevision++;
      change(() => pickedFile = staged);
    } catch (_) {
      if (mounted && current && threadIdentity == thread) {
        change(() => sendError = Copy.chatDraftSaveFailed);
      }
      return;
    } finally {
      if (!retained) await deleteChatRecording(file);
      if (mounted) change(() => picking = false);
    }
    if (mounted && current && threadIdentity == thread) await send();
  }

  Future<void> removeFile() async {
    if (sending || picking) return;
    final previous = pickedFile;
    try {
      if (config.drafts != null) {
        await config.drafts!.clearFile();
      } else if (previous != null) {
        await previous.file.delete();
      }
      if (!mounted) return;
      _photoRevision++;
      change(() => pickedFile = null);
    } catch (_) {
      if (mounted) change(() => sendError = Copy.chatDraftSaveFailed);
    }
  }

  final _photoDirectories = <String, Directory>{};
  bool picking = false;
  bool get current => config.api.isCurrent?.call() != false;

  Future<void> _discardPhotos(Iterable<File> files) => discardChatPhotoFiles(
        files,
        photoDirectories: _photoDirectories,
        drafts: config.drafts,
      );

  Future<void> removePhoto() => removePhotoAt(0);

  Future<void> removePhotoAt(int index) async {
    if (sending || picking || index < 0 || index >= photos.length) return;
    final old = photos[index];
    _photoRevision++;
    change(() => photos = List.of(photos)..removeAt(index));
    _draftChanged();
    await _discardPhotos([old]);
  }

  Future<void> pickPhoto() => _pickPhotos(ImageSource.gallery);
  Future<void> takePhoto() => _pickPhotos(ImageSource.camera);

  Future<void> _pickPhotos(ImageSource source) async {
    if (sending ||
        picking ||
        !draftReady ||
        !current ||
        photos.length >= OriginalPostDraft.maxPhotos ||
        config.api.sendPhoto == null) return;
    final thread = threadIdentity;
    final store = config.drafts;
    bool active() => mounted && current && threadIdentity == thread;
    change(() {
      picking = true;
      sendError = null;
    });
    final staged = <File>[];
    final dirs = <Directory>[];
    var adopted = false;
    try {
      final limit = OriginalPostDraft.maxPhotos - photos.length;
      final selected = await selectChatPickerPhotos(
          config.picker ?? ImagePicker(), source, limit);
      if (selected.isEmpty || !active()) return;
      for (final picked in selected.take(limit)) {
        if (store == null) {
          dirs.add(await Directory.systemTemp.createTemp('weibo-chat-photo-'));
        }
        final file = store == null
            ? await OriginalPostDraftStore.stagePhoto(picked, dirs.last,
                preserveOriginal: true)
            : await store.savePhoto(picked);
        staged.add(file);
        await validateStagedChatPhoto(file);
        if (!active()) return;
      }
      if (pickedFile case final old?) {
        if (store != null) {
          await store.clearFile();
        } else {
          await old.file.delete();
        }
      }
      if (!active()) return;
      _photoRevision++;
      for (final (i, dir) in dirs.indexed) {
        _photoDirectories[staged[i].path] = dir;
      }
      adopted = true;
      change(() {
        photos = [...photos, ...staged];
        pickedFile = null;
      });
      _draftChanged();
    } catch (error) {
      if (active()) {
        change(() => sendError = error is FeedException
            ? error.displayMessage
            : Copy.composerPhotoPickFailed);
      }
    } finally {
      if (!adopted) {
        await cleanupUnadoptedChatPhotos(
            dirs: dirs, staged: staged, store: store);
      }
      if (mounted) change(() => picking = false);
    }
  }

  final messageReplies = <String, ChatReplyRef>{};
  ChatReplyRef? replyTarget;

  void initializeDraft() {
    input.addListener(_draftChanged);
    _draftRestoration = _restoreDraft();
    _draftRestoration.whenComplete(() {
      if (mounted) change(() => draftReady = true);
    });
    _draftLifecycle = AppLifecycleListener(
        onInactive: () => unawaited(_persistDraft()),
        onPause: () => unawaited(_persistDraft()));
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelDraftTimer();
    _draftLifecycle?.dispose();
    _draftLifecycle = null;
    input.removeListener(_draftChanged);
    final store = config.drafts;
    final textChanged = _draftRevision > 0, photoChanged = _photoRevision > 0;
    // Without any edit there is nothing to persist; saving could replace a
    // stored draft with an empty one when the restore failed transiently.
    if (store != null && !_sendingDraft && (textChanged || photoChanged)) {
      final text = input.text;
      final usePhotos = photoChanged || _loadedDraft == null;
      final savedPhotos = usePhotos ? List.of(photos) : const <File>[];
      unawaited(() async {
        await _draftRestoration;
        await store.save(OriginalPostDraft(
          text: textChanged ? text : (_loadedDraft?.text ?? text),
          photos: photoChanged
              ? savedPhotos
              : (_loadedDraft?.photos ?? savedPhotos),
        ));
      }()
          .catchError((Object _) {}));
    }
    input.dispose();
    inputFocus.dispose();
    discardEphemeralOutbox();
    if (!_sendingDraft && store == null) {
      unawaited(_discardPhotos(photos));
      if (pickedFile case final draft?) {
        unawaited(deleteChatRecording(draft.file));
      }
    }
    super.dispose();
  }

  @protected
  void discardEphemeralOutbox() {
    for (final item in outbox.takeEphemeralItems()) {
      unawaited(_discardPhotos(item.photoPaths.map(File.new)));
      unawaited(deleteChatFileQuietly(
          item.filePath == null ? null : File(item.filePath!)));
    }
  }

  void _resetComposer({required bool clearReply}) {
    _draftRevision++;
    _photoRevision++;
    _loadedDraft = const OriginalPostDraft();
    input.clear();
    _cancelDraftTimer();
    photos = const [];
    pickedFile = null;
    if (clearReply) replyTarget = null;
    pendingAtAll = false;
    sendError = null;
    notifyListeners();
  }

  Future<void> send() async {
    final replyTarget = this.replyTarget;
    final remote = config.remote;
    final sendingThread = threadIdentity;
    bool active() => mounted && current && threadIdentity == sendingThread;
    final owner = config.api.uid;
    final drafts = config.drafts;
    final text = input.text.trim();
    final file = pickedFile;
    final sendingPhotos = photos.isEmpty ? const <File>[] : List.of(photos);
    final media = file != null || sendingPhotos.isNotEmpty;
    var replyConsumedByMedia = false;
    final atAll = config.chat.group &&
        remote != null &&
        pendingAtAll &&
        text.isNotEmpty &&
        (_allToken == null || text.contains(_allToken!));
    if (sending || picking || !draftReady || loading || !current) return;
    if (text.isEmpty && !media) return;
    if (!media && replyTarget != null && remote == null) {
      effects.onReplyUnavailable();
      return;
    }
    change(() {
      sending = true;
      sendError = null;
    });
    var delivered = false;
    var sentDraft = OriginalPostDraft(text: input.text, photos: sendingPhotos);
    try {
      _cancelDraftTimer();
      if (drafts case final store?) {
        try {
          await store.save(sentDraft);
        } catch (_) {
          throw const FeedException(Copy.chatDraftSaveFailed);
        }
      }
      if (!active()) return;
      if (file != null) {
        replyConsumedByMedia = await sendChatPickedFile(
          api: config.api,
          chat: config.chat,
          remote: remote,
          file: file,
          text: text,
          replyTarget: replyTarget,
        );
      } else if (sendingPhotos.isNotEmpty) {
        final batchResult = await sendChatPhotoBatch(
          api: config.api,
          chat: config.chat,
          remote: remote,
          drafts: drafts,
          sendingPhotos: sendingPhotos,
          text: text,
          replyTarget: replyTarget,
          initialDraft: sentDraft,
          isThreadCurrent: () =>
              config.api.isCurrent?.call() != false &&
              threadIdentity == sendingThread,
          onBatchAdvanced: (remaining, replyConsumed) {
            if (active()) {
              _photoRevision++;
              _draftRevision++;
              _loadedDraft = remaining;
              change(() {
                photos = remaining.photos;
                if (replyConsumed) this.replyTarget = null;
                pendingAtAll = false;
                input.clear();
              });
            }
          },
          onDiscardUnstoredPhoto: (photoFile) => _discardPhotos([photoFile]),
        );
        if (batchResult == null) return;
        sentDraft = batchResult.draft;
        replyConsumedByMedia = batchResult.replyConsumed;
      } else {
        final sentId = await sendChatTextMessage(
          api: config.api,
          chat: config.chat,
          remote: remote,
          text: text,
          replyTarget: replyTarget,
          atAll: atAll,
        );
        if (sentId != null && replyTarget != null && active()) {
          change(() => messageReplies[sentId] = replyTarget);
        }
      }
      delivered = true;
      AppMutationBus.instance
          .markDirty(AppMutationDomain.chats, ownerUid: owner);
      // Always clear the original account's matching draft, even after disposal.
      var draftCleanupFailed = false;
      try {
        await drafts?.clearAfterSend(sentDraft, expectedFile: file);
      } catch (_) {
        draftCleanupFailed = true;
      }
      if (!active()) return;
      effects.onSent();
      if (config.chat.requiresExplicitHistoryRead && !serviceConnected) {
        change(() => connectedThread = sendingThread);
        startThreadSync();
      }
      if (media && !replyConsumedByMedia && replyTarget != null) {
        effects.onAttachmentSentWithReply();
      }
      final sameReply = this.replyTarget?.id == replyTarget?.id;
      _resetComposer(clearReply: (!media || replyConsumedByMedia) && sameReply);
      if (draftCleanupFailed) {
        change(() => sendError = Copy.chatDraftCleanupFailed);
      }
      if (drafts == null) await _discardPhotos(sendingPhotos);
      if (drafts == null && file != null) await file.file.delete();
      if (!active()) return;
      await refreshAfterSend();
    } catch (error) {
      if (active()) {
        final detail = messageActionError(
            error, Copy.deliveryCouldNotBeConfirmedRefreshThe);
        if (delivered || !isChatDeliveryFailure(error)) {
          change(() => sendError = detail);
          return;
        }
        final remaining = photos;
        final draft = OriginalPostDraft(text: input.text, photos: remaining);
        final staged = await outbox.stage(
            draft, file, this.replyTarget, atAll && pendingAtAll, detail,
            requirePersistentMedia: drafts != null);
        if (!active()) return;
        if (!staged) {
          change(() => sendError = detail);
          return;
        }
        _resetComposer(clearReply: true);
        try {
          await drafts?.clearAfterSend(draft, expectedFile: file);
          if (drafts == null && outbox.persistsMedia) {
            await _discardPhotos(remaining);
            await deleteChatFileQuietly(file?.file);
          }
        } catch (_) {
          if (active()) change(() => sendError = Copy.chatDraftCleanupFailed);
        }
      }
    } finally {
      if (mounted) {
        if (threadIdentity == sendingThread) change(() => sending = false);
      } else {
        if (drafts == null) await _discardPhotos(sendingPhotos);
        if (drafts == null && file != null) {
          await deleteChatRecording(file.file);
        }
      }
    }
  }
}
