import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../feed/feed_data.dart';
import '../../feed/keyword_filters.dart';
import '../../feed/post_snapshot.dart';
import '../../feed/saved_image_tracker.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../messages/messages_api.dart' show MessagesApi;
import '../../reading/media_cache.dart';
import '../../reading/offline_library.dart';
import '../../reading/reading_history.dart';
import '../../reading/reading_store.dart';
import '../../sharing/share_content.dart';
import '../../sharing/share_menu.dart';
import '../../ui/app_ui.dart';
import '../action_composer.dart';
import '../edit_history.dart';
import '../edit_history_page.dart';
import '../original_post_draft.dart';
import '../post_actions.dart';
import '../post_detail_api.dart';
import '../post_visibility.dart';
import '../text_translation.dart';

import 'detail_interaction_row.dart';
import 'detail_media_save.dart';
import 'detail_mutations.dart';
import 'post_detail_controller.dart';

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

extension DetailMenus on PostDetailController {
  Future<void> _saveOffline(ReadingStore store, String uid) async {
    final strings = AppLocalizations.of(context)!;
    final generation = store.generation;
    final post = this.post;
    showAppToast(context, strings.offlineDownloading,
        tone: AppToastTone.neutral);
    try {
      await store.library.download(uid, post,
          refresh: (id) async =>
              (await inputs.api.fetchPost(id, initial: post)).post);
    } catch (error) {
      if (mounted && store.isCurrent(uid, generation)) {
        showAppToast(
            context,
            error is OfflineStorageFull
                ? strings.offlineStorageFull
                : strings.offlineSaveFailed,
            tone: AppToastTone.error);
      }
    }
  }

  Future<void> _removeOffline(
      ReadingStore store, String uid, bool Function() current) async {
    final strings = AppLocalizations.of(context)!;
    final id = post.id;
    final generation = store.generation;
    final confirmed = await showAppConfirmDialog(context,
        title: strings.offlineRemoveDownload,
        message: strings.readingRemoveDownloadImpact,
        cancelLabel: strings.cancel,
        confirmLabel: strings.readingRemove,
        destructive: true);
    if (!confirmed || !current()) return;
    try {
      await store.library.removeDownload(uid, id, generation: generation);
      if (current()) {
        showAppToast(context, strings.readingRemoved,
            tone: AppToastTone.success);
      }
    } catch (_) {
      if (current()) {
        showAppToast(context, strings.readingRemoveFailed,
            tone: AppToastTone.error);
      }
    }
  }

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
          store != null && !store.isCurrent(owner, cacheGeneration!)) return;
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

  Future<void> _edit(PostActionsApi actions) async {
    final owner = ownerUid;
    if (mutating || owner == null) return;
    final current = captureActionSession(actions);
    startMenuMutation();
    try {
      final draft = await actions.prepareEdit(post.id, expectedUid: owner);
      if (!current()) return;
      update(() => menuActionInProgress = false);
      final sent = await Navigator.of(context).push<bool>(MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => ActionComposer(
          title: Copy.editPost,
          submitLabel: Copy.saveChanges,
          editingLivePhoto: draft.hasLivePhoto ||
              post.images.any((image) => image.isLivePhoto),
          initialText: draft.text,
          isCurrent: current,
          sessionChanges: localStore?.cacheRevision,
          getEntitySuggestions: (uri) async {
            void requireCurrent() {
              if (draft.mobileGeneration != actions.generation?.call() ||
                  draft.desktopGeneration !=
                      actions.desktopGeneration?.call()) {
                throw const FeedException(
                    Copy.yourLoginHasChangedReopenTheComposer);
              }
            }

            requireCurrent();
            final result = await actions.getJson(uri);
            requireCurrent();
            return result;
          },
          send: (text) => actions.editPost(draft, text),
        ),
      ));
      if (sent == true && current()) {
        await loadPost();
        if (current())
          showAppToast(context, ui(context, Copy.postSaved),
              tone: AppToastTone.success);
      }
    } catch (error) {
      actionError(error);
    } finally {
      finishMenuMutation();
    }
  }

  Future<void> _changeVisibility(PostActionsApi actions) async {
    final owner = ownerUid;
    if (mutating ||
        owner == null ||
        (post.pinned ?? inputs.initial.pinned) == true) return;
    final current = captureActionSession(actions);
    startMenuMutation();
    try {
      final state =
          await actions.prepareVisibility(post.id, expectedUid: owner);
      if (!current()) return;
      final strings = AppLocalizations.of(context) ??
          lookupAppLocalizations(Localizations.localeOf(context));
      update(() => menuActionInProgress = false);
      final target = await showAppActionSheet<PostVisibility>(
        context,
        title: strings.composerVisibility,
        actions: [
          for (final value in PostVisibility.values)
            if (value == state.policy.current ||
                state.policy.targets.contains(value))
              AppSheetAction(
                value: value,
                label: postVisibilityLabel(strings, value),
                selected: value == state.policy.current,
                enabled: value != state.policy.current,
              ),
        ],
      );
      if (target == null || !current()) return;
      final confirmed = await showAppConfirmDialog(
        context,
        title:
            strings.postVisibilityConfirm(postVisibilityLabel(strings, target)),
        message: target == PostVisibility.everyone
            ? strings.postVisibilityPublicWarning
            : null,
        cancelLabel: strings.cancel,
        confirmLabel: strings.postVisibilityApply,
      );
      if (!confirmed || !current()) return;
      update(() => menuActionInProgress = true);
      PostDetailCache.shared.invalidatePost(post.id);
      final verified = await actions.changeVisibility(state, target);
      PostDetailCache.shared.invalidatePost(post.id);
      if (!current()) return;
      final updated = applyVerifiedVisibility(post, verified),
          previous = detail;
      update(() {
        detail = PostDetail(updated,
            visibility: verified.visibilityLabel,
            canRepost: verified.canRepost,
            liked: previous?.liked,
            favorited: previous?.favorited,
            warning: previous?.warning);
        error = null;
        errorDiagnosticTag = null;
      });
      final store = ReadingScope.of(context);
      if (store?.owner.value == owner)
        unawaited(store!.updatePost(owner, updated).catchError((Object _) {}));
      showAppToast(context, strings.postVisibilitySaved,
          tone: AppToastTone.success);
    } catch (error) {
      actionError(error);
    } finally {
      finishMenuMutation();
    }
  }

  Future<void> _delete(PostActionsApi actions) async {
    final owner = ownerUid;
    if (mutating || owner == null) return;
    final current = captureActionSession(actions);
    final id = post.id;
    startMenuMutation(showProgress: false);
    try {
      final confirmed = await showAppConfirmDialog(
        context,
        title: ui(context, Copy.deletePostQuestion),
        message: ui(context, Copy.deletePostWarning),
        cancelLabel: ui(context, Copy.cancel),
        confirmLabel: ui(context, Copy.deletePost),
        destructive: true,
      );
      if (!confirmed || !current()) return;
      update(() => menuActionInProgress = true);
      await actions.deletePost(id, expectedUid: owner);
      MessagesApi.recordDeletedPost(id);
      if (current() && ModalRoute.isCurrentOf(context) == true) {
        showAppToast(context, ui(context, Copy.postDeleted),
            tone: AppToastTone.success);
        Navigator.of(context).pop();
      }
    } catch (error) {
      actionError(error);
    } finally {
      finishMenuMutation();
    }
  }

  bool get isPostEdited =>
      post.editCount > 0 || EditHistoryStore.instance.hasLocalHistory(post.id);

  Future<void> _openEditHistory() {
    final post = this.post;
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => EditHistoryPage(
          post: post,
          loadHistory: () => fetchWeiboEditHistory(inputs.api.getJson, post.id),
          getJson: inputs.api.getJson,
        ),
      ),
    );
  }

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
    final hasImages = saveableMedia.any((m) => m is SaveableMediaImage);
    final hasVideos = saveableMedia.any((m) => m is SaveableMediaVideo);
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
          if (!pinned && const {0, 1, 6, 10}.contains(post.visibilityType))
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
      _PostMenuAction.viewEditHistory => _openEditHistory(),
      _PostMenuAction.favorite => toggleFavorite(actions!),
      _PostMenuAction.edit => _edit(actions!),
      _PostMenuAction.pin => _togglePin(actions!),
      _PostMenuAction.visibility => _changeVisibility(actions!),
      _PostMenuAction.delete => _delete(actions!),
      _PostMenuAction.saveOffline => _saveOffline(store!, uid!),
      _PostMenuAction.removeOffline => _removeOffline(store!, uid!, current),
      _PostMenuAction.copyFullText =>
        _copyFullText(post.text, strings, current),
      _PostMenuAction.translate => showTextTranslation(context, post.text),
    };
  }

  Future<void> _copyFullText(
    String text,
    AppLocalizations strings,
    bool Function() current,
  ) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (current()) {
        showAppToast(context, strings.shareCopied, tone: AppToastTone.success);
      }
    } catch (_) {
      if (mounted) {
        showAppToast(context, strings.shareFailed, tone: AppToastTone.error);
      }
    }
  }
}

enum _RepostChoice {
  viewPost,
  repost,
  comment,
  like,
  copyFullText,
  translate,
  share,
  viewProfile,
  block,
}

Future<void> showRepostOptions({
  required BuildContext context,
  required DetailInteractionRow Function() currentRow,
  required DetailEntry entry,
  required VoidCallback? openAuthor,
  required bool liked,
  required Future<void> Function(PostActionsApi, String, bool) toggleLike,
  required ValueChanged<bool> setMenuOpen,
}) async {
  final strings = AppLocalizations.of(context) ??
      lookupAppLocalizations(
          Localizations.maybeLocaleOf(context) ?? const Locale('zh'));
  final actions = PostActions.maybeOf(context);
  final filters = KeywordFilterScope.of(context);
  final post = entry.post;
  final hasValidPost = post != null && ShareContent.validId(post.id);
  final hasText = entry.text.trim().isNotEmpty;
  final canMuteAuthor = entry.uid != null &&
      RegExp(r'^[1-9]\d*$').hasMatch(entry.uid!) &&
      entry.author.trim().isNotEmpty;
  final primaryActions = <AppSheetAction<_RepostChoice>>[
    if (currentRow().onOpenPost != null)
      AppSheetAction(
        value: _RepostChoice.viewPost,
        icon: Icons.article_outlined,
        label: strings.viewPostDetail,
      ),
    if (currentRow().onRepostEntry != null && hasValidPost)
      AppSheetAction(
        value: _RepostChoice.repost,
        enabled: currentRow().actionsEnabled,
        icon: Icons.repeat_rounded,
        label: ui(context, Copy.repost),
      ),
    if (currentRow().onCommentEntry != null && hasValidPost)
      AppSheetAction(
        value: _RepostChoice.comment,
        enabled: currentRow().actionsEnabled,
        icon: Icons.chat_bubble_outline_rounded,
        label: ui(context, Copy.comment),
      ),
    if (actions != null && hasValidPost)
      AppSheetAction(
        value: _RepostChoice.like,
        enabled: currentRow().actionsEnabled,
        hapticOnSelect: false,
        icon: liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
        label: ui(context, liked ? Copy.unlike : Copy.like),
      ),
    if (hasText) ...[
      AppSheetAction(
        value: _RepostChoice.copyFullText,
        icon: Icons.content_copy_outlined,
        label: strings.copyFullText,
      ),
      AppSheetAction(
        value: _RepostChoice.translate,
        icon: Icons.translate,
        label: strings.translateText,
      ),
    ],
    if (hasValidPost)
      AppSheetAction(
        value: _RepostChoice.share,
        icon: Icons.ios_share_outlined,
        label: strings.share,
      ),
    if (openAuthor != null)
      AppSheetAction(
        value: _RepostChoice.viewProfile,
        icon: Icons.person_outline_rounded,
        label: strings.viewAuthorProfile,
      ),
  ];
  final blockAction =
      filters != null && (post != null || canMuteAuthor || hasText)
          ? AppSheetAction(
              value: _RepostChoice.block,
              icon: Icons.block_outlined,
              label: strings.feedBlock,
            )
          : null;
  if (primaryActions.isEmpty && blockAction == null) return;

  final id = entry.id;
  final generation = actions?.generation?.call();
  setMenuOpen(true);
  final _RepostChoice? choice;
  try {
    choice = await showAppActionSheet<_RepostChoice>(
      context,
      title: strings.repostOptions,
      subtitle: entry.author.trim().isNotEmpty ? entry.author : null,
      actions: primaryActions.isEmpty ? [blockAction!] : primaryActions,
      footerAction: primaryActions.isEmpty ? null : blockAction,
    );
  } finally {
    setMenuOpen(false);
  }
  if (!context.mounted ||
      choice == null ||
      currentRow().entry.id != id ||
      actions?.generation?.call() != generation) return;
  switch (choice) {
    case _RepostChoice.viewPost:
      currentRow().onOpenPost?.call();
    case _RepostChoice.repost:
      if (currentRow().actionsEnabled && hasValidPost) {
        await currentRow().onRepostEntry?.call(post);
      }
    case _RepostChoice.comment:
      if (currentRow().actionsEnabled && hasValidPost) {
        await currentRow().onCommentEntry?.call(post);
      }
    case _RepostChoice.like:
      if (currentRow().actionsEnabled && actions != null && hasValidPost) {
        unawaited(AppHaptics.light(context));
        await toggleLike(actions, post.id, !liked);
      }
    case _RepostChoice.copyFullText:
      try {
        await Clipboard.setData(ClipboardData(text: entry.text));
        if (context.mounted &&
            currentRow().entry.id == id &&
            actions?.generation?.call() == generation) {
          showAppToast(context, strings.shareCopied,
              tone: AppToastTone.success);
        }
      } catch (_) {
        if (context.mounted) {
          showAppToast(
            context,
            ui(context, Copy.actionFailedCheckTheResultBeforeTrying),
            tone: AppToastTone.error,
          );
        }
      }
    case _RepostChoice.translate:
      await showTextTranslation(context, entry.text);
    case _RepostChoice.share:
      if (hasValidPost) {
        await showShareMenu(context, ShareContent.post(post),
            getJson: currentRow().getJson);
      }
    case _RepostChoice.viewProfile:
      openAuthor?.call();
    case _RepostChoice.block:
      if (filters != null) {
        if (post != null) {
          await showPostBlockMenu(context, filters, post);
        } else {
          await showEntryBlockMenu(
            context,
            filters,
            uid: entry.uid,
            author: entry.author,
          );
        }
      }
  }
}
