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
      if (_photoRevision == 0) change(() => photo = saved.photos.firstOrNull);
      if (_photoRevision == 0) change(() => pickedFile = savedFile);
    } catch (_) {
      if (mounted) change(() => sendError = Copy.chatDraftSaveFailed);
    } finally {
      _restoringDraft = false;
    }
  }

  void _draftChanged() {
    if (_restoringDraft || sending || !current) return;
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
    final draft = OriginalPostDraft(
        text: input.text, photos: [if (photo case final photo?) photo]);
    try {
      await store.save(draft);
    } catch (_) {
      if (mounted) change(() => sendError = Copy.chatDraftSaveFailed);
    }
  }

  File? photo;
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
      final oldDirectory = _photoDirectory, oldFile = pickedFile;
      _photoRevision++;
      change(() {
        pickedFile = next;
        photo = null;
        _photoDirectory = null;
      });
      _draftChanged();
      await _deletePhotoDirectory(oldDirectory);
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

  Directory? _photoDirectory;
  bool picking = false;
  bool get current => config.api.isCurrent?.call() != false;
  Future<void> _deletePhotoDirectory(Directory? directory) async {
    try {
      if (directory != null && await directory.exists())
        await directory.delete(recursive: true);
    } catch (_) {}
  }

  Future<void> removePhoto() async {
    if (sending || picking) return;
    final old = _photoDirectory;
    _photoRevision++;
    change(() {
      photo = null;
      _photoDirectory = null;
    });
    _draftChanged();
    await _deletePhotoDirectory(old);
  }

  Future<void> pickPhoto() async {
    if (sending ||
        picking ||
        !draftReady ||
        !current ||
        config.api.sendPhoto == null) return;
    final owner = config.api.uid,
        target = config.chat.id,
        group = config.chat.group;
    change(() {
      picking = true;
      sendError = null;
    });
    Directory? staging;
    File? stagedPhoto;
    var adopted = false;
    try {
      final picked = await (config.picker ?? ImagePicker())
          .pickImage(source: ImageSource.gallery, requestFullMetadata: false);
      bool stillCurrent() =>
          mounted &&
          current &&
          config.api.uid == owner &&
          config.chat.id == target &&
          config.chat.group == group;
      if (picked == null || !stillCurrent()) return;
      final draftStore = config.drafts;
      if (draftStore == null)
        staging = await Directory.systemTemp.createTemp('weibo-chat-photo-');
      final photo = draftStore == null
          ? await OriginalPostDraftStore.stagePhoto(picked, staging!,
              preserveOriginal: true)
          : await draftStore.savePhoto(picked);
      stagedPhoto = photo;
      if (!const {'jpg', 'jpeg', 'png', 'gif'}
          .contains(photo.path.split('.').last))
        throw const FeedException(Copy.chatPhotoUnsupported);
      if (await photo.length() >= 5 * 1024 * 1024)
        throw const FeedException(Copy.chatPhotoTooLarge);
      if (!stillCurrent()) return;
      final old = _photoDirectory;
      final oldFile = pickedFile;
      if (oldFile != null) {
        if (config.drafts != null)
          await config.drafts!.clearFile();
        else
          await oldFile.file.delete();
      }
      if (!stillCurrent()) return;
      _photoRevision++;
      change(() {
        this.photo = photo;
        pickedFile = null;
        _photoDirectory = staging;
      });
      staging = null;
      adopted = true;
      _draftChanged();
      await _deletePhotoDirectory(old);
    } catch (error) {
      if (mounted)
        change(() => sendError = error is FeedException
            ? error.displayMessage
            : Copy.composerPhotoPickFailed);
    } finally {
      if (!adopted && stagedPhoto != null && config.drafts != null) {
        try {
          await config.drafts!.discardPhoto(stagedPhoto);
        } catch (_) {}
      }
      await _deletePhotoDirectory(staging);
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
      final text = input.text, photo = this.photo;
      unawaited(() async {
        await _draftRestoration;
        await store.save(OriginalPostDraft(
          text: textChanged ? text : (_loadedDraft?.text ?? text),
          photos: photoChanged
              ? [if (photo != null) photo]
              : (_loadedDraft?.photos ?? [if (photo != null) photo]),
        ));
      }()
          .catchError((Object _) {}));
    }
    input.dispose();
    inputFocus.dispose();
    if (!sending) {
      unawaited(_deletePhotoDirectory(_photoDirectory));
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
    final photo = this.photo, sendingDirectory = _photoDirectory;
    if (sending ||
        picking ||
        !draftReady ||
        loading ||
        (text.isEmpty && photo == null && file == null) ||
        !current) return;
    if (file == null &&
        photo == null &&
        replyTarget != null &&
        remote == null) {
      effects.onReplyUnavailable();
      return;
    }
    change(() {
      sending = true;
      sendError = null;
    });
    final sentDraft =
        OriginalPostDraft(text: input.text, photos: [if (photo != null) photo]);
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
      if (file != null) {
        final send = config.api.sendFile;
        if (send == null)
          throw const FeedException(Copy.thisMessageTypeIsNotSupportedYet);
        await send(config.chat, file.file, file.name, text);
      } else if (photo == null && replyTarget != null) {
        final sentId = await remote!.sendStructuredReply(
            group: config.chat.group,
            chatId: config.chat.id,
            text: text,
            replyMessageId: replyTarget.id);
        if (sentId != null &&
            mounted &&
            current &&
            threadIdentity == sendingThread) {
          change(() => messageReplies[sentId] = replyTarget);
        }
      } else if (photo == null) {
        await config.api.sendText(config.chat, text);
      } else {
        final send = config.api.sendPhoto;
        if (send == null)
          throw const FeedException(Copy.composerPhotoUploadFailed);
        await send(config.chat, photo, text);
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
      if ((file != null || photo != null) && replyTarget != null) {
        effects.onAttachmentSentWithReply();
      }
      final directory = _photoDirectory;
      _photoRevision++;
      // Neither the revision-based restore nor dispose() may resurrect the
      // text that was just sent.
      _draftRevision++;
      _loadedDraft = const OriginalPostDraft();
      change(() {
        if (file == null &&
            photo == null &&
            this.replyTarget?.id == replyTarget?.id) {
          this.replyTarget = null;
        }
        this.photo = null;
        pickedFile = null;
        _photoDirectory = null;
      });
      input.clear();
      _draftTimer?.cancel();
      if (draftCleanupFailed)
        change(() => sendError = Copy.chatDraftCleanupFailed);
      await _deletePhotoDirectory(directory);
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
        await _deletePhotoDirectory(sendingDirectory);
        if (drafts == null && file != null)
          await deleteChatRecording(file.file);
      }
    }
  }
}
