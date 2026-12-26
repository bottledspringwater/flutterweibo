import 'dart:io';

import 'package:flutter/services.dart' show MissingPluginException;
import 'package:image_picker/image_picker.dart';

import '../../detail/original_post_draft.dart';
import '../../feed/feed_data.dart';
import '../../l10n/ui_text.dart';
import '../../session/app_mutation_bus.dart';
import '../chat_api.dart';
import '../chat_draft_store.dart';
import '../chat_remote_api.dart';

const _supportedChatPhotoExtensions = {'jpg', 'jpeg', 'png', 'gif'};

Future<void> deleteChatFileQuietly(File? file) async {
  if (file == null) return;
  try {
    await file.delete();
  } catch (_) {}
}

Future<void> discardChatPhotoFiles(
  Iterable<File> files, {
  required Map<String, Directory> photoDirectories,
  ChatDraftStore? drafts,
}) async {
  for (final file in files) {
    try {
      final dir = photoDirectories.remove(file.path);
      if (dir != null) {
        await dir.delete(recursive: true);
      } else {
        await drafts?.discardPhoto(file);
      }
    } catch (_) {}
  }
}

Future<void> cleanupUnadoptedChatPhotos({
  required List<Directory> dirs,
  required List<File> staged,
  ChatDraftStore? store,
}) async {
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

Future<List<XFile>> selectChatPickerPhotos(
  ImagePicker picker,
  ImageSource source,
  int limit,
) async {
  if (source == ImageSource.gallery && limit > 1) {
    try {
      return await picker.pickMultiImage(
        limit: limit,
        requestFullMetadata: false,
      );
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

Future<void> validateStagedChatPhoto(File file) async {
  final path = file.path;
  final slash = path.lastIndexOf('/');
  final dot = path.lastIndexOf('.');
  final ext = dot > slash ? path.substring(dot + 1) : '';
  if (!_supportedChatPhotoExtensions.contains(ext)) {
    throw const FeedException(Copy.chatPhotoUnsupported);
  }
  if (await file.length() >= OriginalPostDraft.maxPhotoBytes) {
    throw const FeedException(Copy.chatPhotoTooLarge);
  }
}

Future<bool> sendChatPickedFile({
  required ChatApi api,
  required ChatConversation chat,
  required ChatRemoteApi? remote,
  required ({File file, String name}) file,
  required String text,
  required ChatReplyRef? replyTarget,
}) async {
  if (replyTarget != null && remote != null && api.sendFileWithReply != null) {
    await api.sendFileWithReply!(
        chat, file.file, file.name, text, replyTarget.id);
    return true;
  }
  final send = api.sendFile;
  if (send == null) {
    throw const FeedException(Copy.thisMessageTypeIsNotSupportedYet);
  }
  await send(chat, file.file, file.name, text);
  return false;
}

Future<({OriginalPostDraft draft, bool replyConsumed})?> sendChatPhotoBatch({
  required ChatApi api,
  required ChatConversation chat,
  required ChatRemoteApi? remote,
  required ChatDraftStore? drafts,
  required List<File> sendingPhotos,
  required String text,
  required ChatReplyRef? replyTarget,
  required OriginalPostDraft initialDraft,
  required bool Function() isThreadCurrent,
  required void Function(OriginalPostDraft remaining, bool replyConsumed)
      onBatchAdvanced,
  required Future<void> Function(File file) onDiscardUnstoredPhoto,
}) async {
  final owner = api.uid;
  var sentDraft = initialDraft;
  var replyConsumed = false;
  for (var i = 0; i < sendingPhotos.length; i++) {
    if (!isThreadCurrent()) return null;
    if (i == 0 &&
        replyTarget != null &&
        remote != null &&
        api.sendPhotoWithReply != null) {
      await api.sendPhotoWithReply!(
          chat, sendingPhotos[i], text, replyTarget.id);
      replyConsumed = true;
    } else {
      final send = api.sendPhoto;
      if (send == null) {
        throw const FeedException(Copy.composerPhotoUploadFailed);
      }
      await send(chat, sendingPhotos[i], i == 0 ? text : '');
    }
    if (i + 1 == sendingPhotos.length) break;
    AppMutationBus.instance.markDirty(AppMutationDomain.chats, ownerUid: owner);
    final remaining = OriginalPostDraft(photos: sendingPhotos.sublist(i + 1));
    onBatchAdvanced(remaining, replyConsumed);
    if (drafts == null) {
      await onDiscardUnstoredPhoto(sendingPhotos[i]);
    } else if (!await drafts.advanceBatch(sentDraft, remaining)) {
      throw const FeedException(Copy.chatDraftCleanupFailed);
    }
    sentDraft = remaining;
  }
  return (draft: sentDraft, replyConsumed: replyConsumed);
}

Future<String?> sendChatTextMessage({
  required ChatApi api,
  required ChatConversation chat,
  required ChatRemoteApi? remote,
  required String text,
  required ChatReplyRef? replyTarget,
  required bool atAll,
}) async {
  if (atAll || replyTarget != null) {
    return atAll
        ? await remote!.sendGroupTextWithMentions(
            gid: chat.id,
            text: text,
            atAll: true,
            replyMessageId: replyTarget?.id)
        : await remote!.sendStructuredReply(
            group: chat.group,
            chatId: chat.id,
            text: text,
            replyMessageId: replyTarget!.id);
  }
  await api.sendText(chat, text);
  return null;
}
