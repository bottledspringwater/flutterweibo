import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../feed/feed_data.dart';
import '../../feed/keyword_filters.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../messages/messages_api.dart' show MessagesApi;
import '../../reading/media_cache.dart';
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
import 'numeric_id.dart';
import 'post_detail_controller.dart';

const _fallbackLocale = Locale('zh');

Future<void> copyDetailTextToClipboard(
  BuildContext context, {
  required String text,
  required String successMessage,
  required String failureMessage,
  required bool Function() canToastSuccess,
}) async {
  try {
    await Clipboard.setData(ClipboardData(text: text));
    if (canToastSuccess()) {
      showAppToast(context, successMessage, tone: AppToastTone.success);
    }
  } catch (_) {
    if (context.mounted) {
      showAppToast(context, failureMessage, tone: AppToastTone.error);
    }
  }
}

Future<void> saveDetailPostOffline(
  PostDetailController controller,
  ReadingStore store,
  String uid,
) async {
  final context = controller.context;
  final strings = AppLocalizations.of(context)!;
  final generation = store.generation;
  final post = controller.post;
  showAppToast(context, strings.offlineDownloading, tone: AppToastTone.neutral);
  try {
    await store.library.download(
      uid,
      post,
      refresh: (id) async =>
          (await controller.inputs.api.fetchPost(id, initial: post)).post,
    );
  } catch (error) {
    if (controller.mounted && store.isCurrent(uid, generation)) {
      showAppToast(
        context,
        error is OfflineStorageFull
            ? strings.offlineStorageFull
            : strings.offlineSaveFailed,
        tone: AppToastTone.error,
      );
    }
  }
}

Future<void> removeDetailPostOffline(
  PostDetailController controller,
  ReadingStore store,
  String uid,
  bool Function() current,
) async {
  final context = controller.context;
  final strings = AppLocalizations.of(context)!;
  final id = controller.post.id;
  final generation = store.generation;
  final confirmed = await showAppConfirmDialog(
    context,
    title: strings.offlineRemoveDownload,
    message: strings.readingRemoveDownloadImpact,
    cancelLabel: strings.cancel,
    confirmLabel: strings.readingRemove,
    destructive: true,
  );
  if (!confirmed || !current()) return;
  try {
    await store.library.removeDownload(uid, id, generation: generation);
    if (current()) {
      showAppToast(context, strings.readingRemoved, tone: AppToastTone.success);
    }
  } catch (_) {
    if (current()) {
      showAppToast(context, strings.readingRemoveFailed,
          tone: AppToastTone.error);
    }
  }
}

Future<void> openDetailPostEditComposer(
  PostDetailController controller,
  PostActionsApi actions,
) async {
  final owner = controller.ownerUid;
  if (controller.mutating || owner == null) return;
  final context = controller.context;
  final current = controller.captureActionSession(actions);
  controller.startMenuMutation();
  try {
    final draft =
        await actions.prepareEdit(controller.post.id, expectedUid: owner);
    if (!current()) return;
    controller.update(() => controller.menuActionInProgress = false);
    final sent = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => ActionComposer(
          title: Copy.editPost,
          submitLabel: Copy.saveChanges,
          editingLivePhoto: draft.hasLivePhoto ||
              controller.post.images.any((image) => image.isLivePhoto),
          initialText: draft.text,
          isCurrent: current,
          sessionChanges: controller.localStore?.cacheRevision,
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
      ),
    );
    if (sent == true && current()) {
      await controller.loadPost();
      if (current()) {
        showAppToast(context, ui(context, Copy.postSaved),
            tone: AppToastTone.success);
      }
    }
  } catch (error) {
    controller.actionError(error);
  } finally {
    controller.finishMenuMutation();
  }
}

Future<void> changeDetailPostVisibility(
  PostDetailController controller,
  PostActionsApi actions,
) async {
  final owner = controller.ownerUid;
  if (controller.mutating ||
      owner == null ||
      (controller.post.pinned ?? controller.inputs.initial.pinned) == true) {
    return;
  }
  final context = controller.context;
  final current = controller.captureActionSession(actions);
  controller.startMenuMutation();
  try {
    final state =
        await actions.prepareVisibility(controller.post.id, expectedUid: owner);
    if (!current()) return;
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    controller.update(() => controller.menuActionInProgress = false);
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
    controller.update(() => controller.menuActionInProgress = true);
    PostDetailCache.shared.invalidatePost(controller.post.id);
    final verified = await actions.changeVisibility(state, target);
    PostDetailCache.shared.invalidatePost(controller.post.id);
    if (!current()) return;
    final updated = applyVerifiedVisibility(controller.post, verified);
    final previous = controller.detail;
    controller.update(() {
      controller.detail = PostDetail(
        updated,
        visibility: verified.visibilityLabel,
        canRepost: verified.canRepost,
        liked: previous?.liked,
        favorited: previous?.favorited,
        warning: previous?.warning,
      );
      controller.error = null;
      controller.errorDiagnosticTag = null;
    });
    final store = ReadingScope.of(context);
    if (store?.owner.value == owner) {
      unawaited(store!.updatePost(owner, updated).catchError((Object _) {}));
    }
    showAppToast(context, strings.postVisibilitySaved,
        tone: AppToastTone.success);
  } catch (error) {
    controller.actionError(error);
  } finally {
    controller.finishMenuMutation();
  }
}

Future<void> confirmAndDeleteDetailPost(
  PostDetailController controller,
  PostActionsApi actions,
) async {
  final owner = controller.ownerUid;
  if (controller.mutating || owner == null) return;
  final context = controller.context;
  final current = controller.captureActionSession(actions);
  final id = controller.post.id;
  controller.startMenuMutation(showProgress: false);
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
    controller.update(() => controller.menuActionInProgress = true);
    await actions.deletePost(id, expectedUid: owner);
    MessagesApi.recordDeletedPost(id);
    if (current() && ModalRoute.isCurrentOf(context) == true) {
      showAppToast(context, ui(context, Copy.postDeleted),
          tone: AppToastTone.success);
      Navigator.of(context).pop();
    }
  } catch (error) {
    controller.actionError(error);
  } finally {
    controller.finishMenuMutation();
  }
}

Future<void> openDetailEditHistory(PostDetailController controller) {
  final post = controller.post;
  return Navigator.of(controller.context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => EditHistoryPage(
        post: post,
        loadHistory: () =>
            fetchWeiboEditHistory(controller.inputs.api.getJson, post.id),
        getJson: controller.inputs.api.getJson,
      ),
    ),
  );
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
          Localizations.maybeLocaleOf(context) ?? _fallbackLocale);
  final actions = PostActions.maybeOf(context);
  final filters = KeywordFilterScope.of(context);
  final post = entry.post;
  final hasValidPost = post != null && ShareContent.validId(post.id);
  final hasText = entry.text.trim().isNotEmpty;
  final canMuteAuthor = entry.uid != null &&
      isPositiveDecimalId(entry.uid!) &&
      entry.author.trim().isNotEmpty;
  final row = currentRow();
  final primaryActions = <AppSheetAction<_RepostChoice>>[
    if (row.onOpenPost != null)
      AppSheetAction(
        value: _RepostChoice.viewPost,
        icon: Icons.article_outlined,
        label: strings.viewPostDetail,
      ),
    if (row.onRepostEntry != null && hasValidPost)
      AppSheetAction(
        value: _RepostChoice.repost,
        enabled: row.actionsEnabled,
        icon: Icons.repeat_rounded,
        label: ui(context, Copy.repost),
      ),
    if (row.onCommentEntry != null && hasValidPost)
      AppSheetAction(
        value: _RepostChoice.comment,
        enabled: row.actionsEnabled,
        icon: Icons.chat_bubble_outline_rounded,
        label: ui(context, Copy.comment),
      ),
    if (actions != null && hasValidPost)
      AppSheetAction(
        value: _RepostChoice.like,
        enabled: row.actionsEnabled,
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
      actions?.generation?.call() != generation) {
    return;
  }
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
      await copyDetailTextToClipboard(
        context,
        text: entry.text,
        successMessage: strings.shareCopied,
        failureMessage:
            ui(context, Copy.actionFailedCheckTheResultBeforeTrying),
        canToastSuccess: () =>
            context.mounted &&
            currentRow().entry.id == id &&
            actions?.generation?.call() == generation,
      );
    case _RepostChoice.translate:
      await showTextTranslation(context, entry.text);
    case _RepostChoice.share:
      if (hasValidPost) {
        await showShareMenu(
          context,
          ShareContent.post(post),
          getJson: currentRow().getJson,
        );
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
