import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart' show MissingPluginException;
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
    notifyListeners();
  }

  bool get loading;
  Future<void> refreshAfterSend();
  void startThreadSync();
  bool sending = false;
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
  late final Future<void> _draftRestoration;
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
      if (_photoRevision == 0) change(() => photos = List.of(saved.photos));
      if (_photoRevision == 0) change(() => pickedFile = savedFile);
    } catch (_) {
      if (mounted) change(() => sendError = Copy.chatDraftSaveFailed);
    } finally {
      _restoringDraft = false;
    }
  }

  void _draftChanged() {
    if (_restoringDraft || sending || !current) return;
    if (_allToken != null && !input.text.contains(_allToken!))
      pendingAtAll = false;
    _draftRevision++;
    _draftTimer?.cancel();
    _draftTimer = Timer(
        const Duration(milliseconds: 300), () => unawaited(_persistDraft()));
  }

  Future<void> _persistDraft() async {
    final store = config.drafts;
    if (store == null) return;
    final thread = threadIdentity;
    await _draftRestoration;
    if (!mounted || sending || !current || threadIdentity != thread) return;
    final draft = OriginalPostDraft(text: input.text, photos: List.of(photos));
    try {
      await store.save(draft);
    } catch (_) {
      if (mounted) change(() => sendError = Copy.chatDraftSaveFailed);
    }
  }

  List<File> photos = [];
  File? get photo => photos.firstOrNull;
  set photo(File? value) => photos = [if (value != null) value];

  bool pendingAtAll = false;
  String? _allToken;
  void markAtAll([String? name]) {
    _allToken = name == null ? null : '@$name';
    pendingAtAll = true;
  }

  void insertMention(String name) {
    if (sending || !current || name.trim().isEmpty) return;
    final selection = input.selection;
    final start = selection.isValid ? selection.start : input.text.length;
    final end = selection.isValid ? selection.end : start;
    final mention = '@${name.trim()} ';
    input.value = TextEditingValue(
        text: input.text.replaceRange(start, end, mention),
        selection: TextSelection.collapsed(offset: start + mention.length));
    notifyListeners();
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
      final next = config.drafts == null
          ? picked
          : await config.drafts!.stageFile(picked.file, picked.name);
      if (!mounted || !current) return;
      final oldPhotos = photos, oldFile = pickedFile;
      _photoRevision++;
      change(() {
        pickedFile = next;
        photo = null;
      });
      _draftChanged();
      await _discardPhotos(oldPhotos);
      if (config.drafts == null && oldFile != null) await oldFile.file.delete();
      if (config.drafts == null) picked = null;
    } catch (_) {
      if (mounted) change(() => sendError = Copy.composerPhotoPickFailed);
    } finally {
      if (picked != null) {
        try {
          await picked.file.delete();
        } catch (_) {}
      }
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
      if (config.drafts != null)
        await config.drafts!.clearFile();
      else if (previous != null) await previous.file.delete();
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

  Future<void> _discardPhotos(Iterable<File> files) async {
    for (final file in files) {
      try {
        final dir = _photoDirectories.remove(file.path);
        if (dir != null) {
          await dir.delete(recursive: true);
        } else {
          await config.drafts?.discardPhoto(file);
        }
      } catch (_) {}
    }
  }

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

  Future<List<XFile>> _selectPhotos(ImageSource source, int limit) async {
    final picker = config.picker ?? ImagePicker();
    if (source == ImageSource.gallery && limit > 1) {
      try {
        return await picker.pickMultiImage(
            limit: limit, requestFullMetadata: false);
      } on MissingPluginException {
        // Older platforms expose only the single-image picker.
      } on UnimplementedError {
        // Fall through to the single-image picker.
      }
    }
    final selected =
        await picker.pickImage(source: source, requestFullMetadata: false);
    return [if (selected != null) selected];
  }

  Future<void> _pickPhotos(ImageSource source) async {
    if (sending ||
        picking ||
        !draftReady ||
        !current ||
        photos.length >= 9 ||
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
      final limit = 9 - photos.length;
      final selected = await _selectPhotos(source, limit);
      if (selected.isEmpty || !active()) return;
      for (final picked in selected.take(limit)) {
        if (store == null)
          dirs.add(await Directory.systemTemp.createTemp('weibo-chat-photo-'));
        final file = store == null
            ? await OriginalPostDraftStore.stagePhoto(picked, dirs.last,
                preserveOriginal: true)
            : await store.savePhoto(picked);
        staged.add(file);
        if (!const {'jpg', 'jpeg', 'png', 'gif'}
            .contains(file.path.split('.').last))
          throw const FeedException(Copy.chatPhotoUnsupported);
        if (await file.length() >= 5 * 1024 * 1024)
          throw const FeedException(Copy.chatPhotoTooLarge);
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
      if (active())
        change(() => sendError = error is FeedException
            ? error.displayMessage
            : Copy.composerPhotoPickFailed);
    } finally {
      if (!adopted) {
        for (final dir in dirs) {
          try {
            await dir.delete(recursive: true);
          } catch (_) {}
        }
        for (final file in staged) {
          try {
            await store?.discardPhoto(file);
          } catch (_) {}
        }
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
    _draftTimer?.cancel();
    _draftLifecycle?.dispose();
    input.removeListener(_draftChanged);
    final store = config.drafts;
    final textChanged = _draftRevision > 0, photoChanged = _photoRevision > 0;
    // Without any edit there is nothing to persist; saving could replace a
    // stored draft with an empty one when the restore failed transiently.
    if (store != null && !sending && (textChanged || photoChanged)) {
      final text = input.text, savedPhotos = List.of(photos);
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
    if (!sending) {
      if (store == null) unawaited(_discardPhotos(photos));
      if (pickedFile case final draft? when store == null) {
        unawaited(deleteChatRecording(draft.file));
      }
    }
    super.dispose();
  }

  Future<void> send() async {
    final replyTarget = this.replyTarget;
    final remote = config.remote;
    final sendingThread = threadIdentity;
    final owner = config.api.uid;
    final drafts = config.drafts;
    final text = input.text.trim();
    final file = pickedFile;
    final sendingPhotos = List.of(photos);
    final media = file != null || sendingPhotos.isNotEmpty;
    var replyConsumedByMedia = false;
    final atAll = config.chat.group &&
        remote != null &&
        pendingAtAll &&
        text.isNotEmpty &&
        (_allToken == null || text.contains(_allToken!));
    if (sending ||
        picking ||
        !draftReady ||
        loading ||
        (text.isEmpty && !media) ||
        !current) return;
    if (!media && replyTarget != null && remote == null) {
      effects.onReplyUnavailable();
      return;
    }
    change(() {
      sending = true;
      sendError = null;
    });
    var sentDraft = OriginalPostDraft(text: input.text, photos: sendingPhotos);
    try {
      _draftTimer?.cancel();
      if (drafts case final store?) {
        try {
          await store.save(sentDraft);
        } catch (_) {
          throw const FeedException(Copy.chatDraftSaveFailed);
        }
      }
      if (!mounted || !current || threadIdentity != sendingThread) return;
      final api = config.api, chat = config.chat;
      if (file != null) {
        if (replyTarget != null &&
            remote != null &&
            api.sendFileWithReply != null) {
          await api.sendFileWithReply!(
              chat, file.file, file.name, text, replyTarget.id);
          replyConsumedByMedia = true;
        } else {
          final send = api.sendFile;
          if (send == null)
            throw const FeedException(Copy.thisMessageTypeIsNotSupportedYet);
          await send(chat, file.file, file.name, text);
        }
      } else if (sendingPhotos.isNotEmpty) {
        for (var i = 0; i < sendingPhotos.length; i++) {
          if (api.isCurrent?.call() == false || threadIdentity != sendingThread)
            return;
          if (i == 0 &&
              replyTarget != null &&
              remote != null &&
              api.sendPhotoWithReply != null) {
            await api.sendPhotoWithReply!(
                chat, sendingPhotos[i], text, replyTarget.id);
            replyConsumedByMedia = true;
          } else {
            final send = api.sendPhoto;
            if (send == null)
              throw const FeedException(Copy.composerPhotoUploadFailed);
            await send(chat, sendingPhotos[i], i == 0 ? text : '');
          }
          if (i + 1 == sendingPhotos.length) break;
          AppMutationBus.instance
              .markDirty(AppMutationDomain.chats, ownerUid: owner);
          final remaining =
              OriginalPostDraft(photos: sendingPhotos.sublist(i + 1));
          if (mounted && current && threadIdentity == sendingThread) {
            _photoRevision++;
            _draftRevision++;
            _loadedDraft = remaining;
            change(() {
              photos = remaining.photos;
              if (replyConsumedByMedia) this.replyTarget = null;
              pendingAtAll = false;
              input.clear();
            });
          }
          if (drafts == null) {
            await _discardPhotos([sendingPhotos[i]]);
          } else if (!await drafts.advanceBatch(sentDraft, remaining)) {
            throw const FeedException(Copy.chatDraftCleanupFailed);
          }
          sentDraft = remaining;
        }
      } else if (atAll || replyTarget != null) {
        final sentId = atAll
            ? await remote.sendGroupTextWithMentions(
                gid: chat.id,
                text: text,
                atAll: true,
                replyMessageId: replyTarget?.id)
            : await remote!.sendStructuredReply(
                group: chat.group,
                chatId: chat.id,
                text: text,
                replyMessageId: replyTarget!.id);
        if (sentId != null &&
            replyTarget != null &&
            mounted &&
            current &&
            threadIdentity == sendingThread) {
          change(() => messageReplies[sentId] = replyTarget);
        }
      } else {
        await api.sendText(chat, text);
      }
      AppMutationBus.instance
          .markDirty(AppMutationDomain.chats, ownerUid: owner);
      // The store is bound to the sending account and conversation and only
      // clears when it still holds exactly the sent draft, so run the cleanup
      // even if the route was popped or the account changed mid-send. Otherwise
      // the already-delivered text/file would be restored as a draft.
      var draftCleanupFailed = false;
      try {
        await drafts?.clearAfterSend(sentDraft, expectedFile: file);
      } catch (_) {
        draftCleanupFailed = true;
      }
      if (!mounted || !current || threadIdentity != sendingThread) return;
      effects.onSent();
      if (config.chat.requiresExplicitHistoryRead && !serviceConnected) {
        change(() => connectedThread = sendingThread);
        startThreadSync();
      }
      if (media && !replyConsumedByMedia && replyTarget != null) {
        effects.onAttachmentSentWithReply();
      }

      _photoRevision++;
      // Neither the revision-based restore nor dispose() may resurrect the
      // text that was just sent.
      _draftRevision++;
      _loadedDraft = const OriginalPostDraft();
      change(() {
        if ((!media || replyConsumedByMedia) &&
            this.replyTarget?.id == replyTarget?.id) {
          this.replyTarget = null;
        }
        pendingAtAll = false;
        photos = [];
        pickedFile = null;
      });
      input.clear();
      _draftTimer?.cancel();
      if (draftCleanupFailed)
        change(() => sendError = Copy.chatDraftCleanupFailed);
      if (drafts == null) await _discardPhotos(sendingPhotos);
      if (drafts == null && file != null) await file.file.delete();
      if (!mounted || !current || threadIdentity != sendingThread) return;
      await refreshAfterSend();
    } catch (error) {
      if (mounted && current && threadIdentity == sendingThread) {
        change(() => sendError = messageActionError(
            error, Copy.deliveryCouldNotBeConfirmedRefreshThe));
      }
    } finally {
      if (mounted) {
        change(() => sending = false);
      } else {
        if (drafts == null) await _discardPhotos(sendingPhotos);
        if (drafts == null && file != null)
          await deleteChatRecording(file.file);
      }
    }
  }
}
