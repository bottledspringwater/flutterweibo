import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../feed/post_snapshot.dart';
import '../../feed/saved_image_tracker.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../reading/offline_library.dart';
import '../../ui/app_ui.dart';
import '../edit_history.dart';
import '../post_actions.dart';
import '../post_detail_api.dart';
import '../text_translation.dart';

import 'detail_media_save.dart';
import 'detail_mutations.dart';
import 'detail_sheets_support.dart';
import 'post_detail_controller.dart';

export 'detail_sheets_support.dart' show showRepostOptions;

enum _PostMenuAction {
  saveAllMedia,
  favorite,
  viewEditHistory,
  edit,
  pin,
  visibility,
  delete,
  saveOffline,
  removeOffline,
  copyFullText,
  translate,
}

const _editableVisibilityTypes = {0, 1, 6, 10};

extension DetailMenus on PostDetailController {
  Future<void> _togglePin(PostActionsApi actions) async {
    final owner = ownerUid;
    if (mutating || owner == null || post.authorUid != owner) return;
    final id = post.id,
        store = localStore,
        cacheGeneration = localStore?.generation;
    final pinned = !(post.pinned ?? inputs.initial.pinned ?? false);
    final current = captureActionSession(actions);
    startMenuMutation();
    try {
      PostDetailCache.shared.invalidatePost(id);
      final result = await actions.setPinned(id, pinned, expectedUid: owner);
      PostDetailCache.shared.invalidatePost(id);
      if (!current() ||
          actions.generation?.call() != result.mobileGeneration ||
          actions.desktopGeneration?.call() != result.desktopGeneration ||
          store != null && !store.isCurrent(owner, cacheGeneration!)) {
        return;
      }
      final previous = detail;
      final updated = applyPostPin(post, result.post.pin!);
      update(() {
        detail = PostDetail(updated,
            visibility: updated.visibilityLabel,
            canRepost: updated.canRepost,
            liked: previous?.liked,
            favorited: previous?.favorited,
            warning: previous?.warning);
        error = null;
        errorDiagnosticTag = null;
      });
      if (store != null) {
        unawaited(store
            .updatePins(owner, result.pins, observedAt: result.observedAt)
            .catchError((Object _) {}));
        unawaited(store.updatePost(owner, updated).catchError((Object _) {}));
      }
      final strings = AppLocalizations.of(context) ??
          lookupAppLocalizations(Localizations.localeOf(context));
      showAppToast(
          context, pinned ? strings.postPinSaved : strings.postPinRemoved,
          tone: AppToastTone.success);
    } catch (error) {
      actionError(error);
    } finally {
      finishMenuMutation();
    }
  }

  bool get isPostEdited =>
      post.editCount > 0 || EditHistoryStore.instance.hasLocalHistory(post.id);

  Future<void> openPostMenu(
    PostActionsApi? actions, {
    required bool enabled,
    required bool localEnabled,
  }) async {
    if (openingPostMenu) return;
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final pinned = (post.pinned ?? inputs.initial.pinned) == true;
    final current = captureActionSession(actions);
    final store = localEnabled ? localStore : null;
    final uid = store?.owner.value;
    var offlineState = OfflineDownloadState.none;
    if (store != null && uid != null) {
      openingPostMenu = true;
      try {
        offlineState = await store.library.downloadState(uid, post.id);
      } catch (_) {
        // Keep the rest of the menu available if local storage cannot be read.
      } finally {
        openingPostMenu = false;
      }
      if (!current()) return;
    }
    final saved = offlineState == OfflineDownloadState.complete;
    final saving = offlineState == OfflineDownloadState.downloading;
    final saveableMedia = collectPostSaveableMedia(post);
    var hasImages = false;
    var hasVideos = false;
    for (final media in saveableMedia) {
      if (media is SaveableMediaImage) {
        hasImages = true;
      } else if (media is SaveableMediaVideo) {
        hasVideos = true;
      }
      if (hasImages && hasVideos) break;
    }
    final count = saveableMedia.length;
    final action = await showAppActionSheet<_PostMenuAction>(
      context,
      title: ui(context, Copy.moreOptions),
      subtitle: saved ? strings.offlineDownloaded : null,
      actions: [
        if (ownerUid != null && ownerUid == post.authorUid) ...[
          if (pinned || post.visibilityType == 0)
            AppSheetAction(
              value: _PostMenuAction.pin,
              label: pinned ? strings.unpinPost : strings.pinPost,
              icon: pinned ? Icons.push_pin : Icons.push_pin_outlined,
              enabled: enabled,
            ),
          AppSheetAction(
            value: _PostMenuAction.edit,
            label: ui(context, Copy.editPost),
            icon: Icons.edit_outlined,
            enabled: enabled,
          ),
          if (!pinned && _editableVisibilityTypes.contains(post.visibilityType))
            AppSheetAction(
              value: _PostMenuAction.visibility,
              label: strings.composerVisibility,
              icon: Icons.visibility_outlined,
              enabled: enabled,
            ),
          AppSheetAction(
            value: _PostMenuAction.delete,
            label: ui(context, Copy.deletePost),
            icon: Icons.delete_outline,
            enabled: enabled,
            destructive: true,
          ),
        ],
        AppSheetAction(
          value: _PostMenuAction.favorite,
          label: ui(context, favorited ? Copy.removeBookmark : Copy.bookmark),
          icon: favorited ? Icons.bookmark : Icons.bookmark_border,
          highlighted: favorited,
          hapticOnSelect: false,
          enabled: actions != null && !mutating,
        ),
        if (isPostEdited)
          AppSheetAction(
            value: _PostMenuAction.viewEditHistory,
            label: strings.viewEditHistory,
            icon: Icons.history_rounded,
          ),
        if (post.text.trim().isNotEmpty) ...[
          AppSheetAction(
            value: _PostMenuAction.copyFullText,
            label: strings.copyFullText,
            icon: Icons.content_copy_outlined,
          ),
          AppSheetAction(
            value: _PostMenuAction.translate,
            label: strings.translateText,
            icon: Icons.translate,
          ),
        ],
        if (saveableMedia.isNotEmpty)
          AppSheetAction(
            value: _PostMenuAction.saveAllMedia,
            icon: Icons.download_outlined,
            label: switch ((hasImages, hasVideos)) {
              (_, false) => count == 1
                  ? strings.detailSaveOriginalImage
                  : strings.detailSaveAllOriginalImages(count),
              (false, true) => count == 1
                  ? strings.detailSaveVideo
                  : strings.detailSaveAllVideos(count),
              (true, true) => strings.detailSaveAllMedia(count),
            },
          ),
        if (uid != null && !saved)
          AppSheetAction(
            value: _PostMenuAction.saveOffline,
            label:
                saving ? strings.offlineDownloading : strings.offlineDownload,
            icon: Icons.save_outlined,
            enabled: !saving,
          ),
        if (offlineState != OfflineDownloadState.none)
          AppSheetAction(
            value: _PostMenuAction.removeOffline,
            label: strings.offlineRemoveDownload,
            icon: Icons.delete_outline,
            destructive: true,
          ),
      ],
    );
    if (!current() || action == null) return;
    await switch (action) {
      _PostMenuAction.saveAllMedia => saveAllMedia(saveableMedia),
      _PostMenuAction.viewEditHistory => openDetailEditHistory(this),
      _PostMenuAction.favorite => toggleFavorite(actions!),
      _PostMenuAction.edit => openDetailPostEditComposer(this, actions!),
      _PostMenuAction.pin => _togglePin(actions!),
      _PostMenuAction.visibility => changeDetailPostVisibility(this, actions!),
      _PostMenuAction.delete => confirmAndDeleteDetailPost(this, actions!),
      _PostMenuAction.saveOffline => saveDetailPostOffline(this, store!, uid!),
      _PostMenuAction.removeOffline =>
        removeDetailPostOffline(this, store!, uid!, current),
      _PostMenuAction.copyFullText => copyDetailTextToClipboard(
          context,
          text: post.text,
          successMessage: strings.shareCopied,
          failureMessage: strings.shareFailed,
          canToastSuccess: current,
        ),
      _PostMenuAction.translate => showTextTranslation(context, post.text),
    };
  }
}
