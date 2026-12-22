import 'dart:async';

import 'package:clock/clock.dart';
import 'package:material_ui/material_ui.dart';

import '../../feed/feed_actions_settings.dart';
import '../../feed/feed_data.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../sharing/share_content.dart';
import '../../ui/app_ui.dart';
import '../action_composer.dart';
import '../post_actions.dart';
import '../post_detail_api.dart';

import 'post_detail_controller.dart';

extension DetailMutations on PostDetailController {
  Future<void> compose(PostActionsApi api, {required bool repost}) async {
    if (mutating || loading) return;
    update(() => mutating = true);
    final sent = await openInteractionComposer(
      context,
      actions: api,
      title: repost ? Copy.repost : Copy.comment,
      target: DraftTarget(
          postId: inputs.initial.id, quote: ComposerQuote.post(post)),
      quoteBelow: repost,
      allowEmpty: repost,
      initialText: repost ? repostChainPrefix(post) : '',
      cursorAtStart: repost && post.retweet != null,
      offerLongPressGuard: true,
      sendWithPhotoOptions: (text, photo, originalPhotos) => repost
          ? api.repost(inputs.initial.id, text,
              photo: photo, originalPhotos: originalPhotos)
          : api.comment(inputs.initial.id, text,
              photo: photo, originalPhotos: originalPhotos),
    );
    if (!mounted) return;
    if (sent == true) {
      showAppToast(
          context, ui(context, repost ? Copy.reposted : Copy.commentSent),
          tone: AppToastTone.success);
      await afterAction(repost ? DetailTab.reposts : DetailTab.comments);
    }
    if (mounted) update(() => mutating = false);
  }

  Future<void> composeForPost(
    PostActionsApi api,
    WeiboPost target, {
    required bool repost,
  }) async {
    if (mutating || loading || !ShareContent.validId(target.id)) return;
    final current = captureActionSession(api);
    update(() => mutating = true);
    try {
      var effectiveTarget = target;
      if (repost) {
        if (target.canRepost == false) {
          throw const FeedException(Copy.repostingIsUnavailableForThisPost2);
        }
        if (target.canRepost == null || target.isLongText) {
          final detail = await inputs.api.fetchPost(target.id);
          if (!current()) return;
          if (detail.canRepost == false) {
            throw const FeedException(Copy.repostingIsUnavailableForThisPost2);
          }
          effectiveTarget = detail.post;
        }
      }
      if (!current()) return;
      final sent = await openInteractionComposer(
        context,
        actions: api,
        title: repost ? Copy.repost : Copy.comment,
        target: DraftTarget(
            postId: target.id, quote: ComposerQuote.post(effectiveTarget)),
        quoteBelow: repost,
        allowEmpty: repost,
        initialText: repost ? repostChainPrefix(effectiveTarget) : '',
        cursorAtStart: repost && effectiveTarget.retweet != null,
        sendWithPhotoOptions: (text, photo, originalPhotos) => repost
            ? api.repost(target.id, text,
                photo: photo, originalPhotos: originalPhotos)
            : api.comment(target.id, text,
                photo: photo, originalPhotos: originalPhotos),
      );
      if (sent == true && current()) {
        showAppToast(
            context, ui(context, repost ? Copy.reposted : Copy.commentSent),
            tone: AppToastTone.success);
      }
    } catch (error) {
      if (current()) actionError(error);
    } finally {
      if (mounted) update(() => mutating = false);
    }
  }

  Future<bool> replyToComment(
    PostActionsApi actions,
    DetailEntry entry, {
    bool refreshTopList = true,
  }) async {
    if (mutating) return false;
    update(() => mutating = true);
    try {
      final sent = await openInteractionComposer(
        context,
        actions: actions,
        title: CopyMessage(Copy.replyTo, [entry.author]),
        target: DraftTarget(
            postId: inputs.initial.id,
            commentId: entry.id,
            quote: ComposerQuote.comment(entry)),
        sendWithPhotoOptions: (text, photo, originalPhotos) => actions.reply(
            inputs.initial.id, entry.id, text,
            photo: photo, originalPhotos: originalPhotos),
      );
      if (sent != true || !mounted) return false;
      showAppToast(context, ui(context, Copy.replySent),
          tone: AppToastTone.success);
      if (refreshTopList) await afterAction(DetailTab.comments);
      return true;
    } finally {
      if (mounted) update(() => mutating = false);
    }
  }

  bool canDeleteComment(DetailEntry entry) =>
      ownerUid != null && (entry.uid == ownerUid || post.authorUid == ownerUid);

  Future<bool> deleteComment(PostActionsApi actions, DetailEntry entry) async {
    if (!mounted || mutating || !canDeleteComment(entry)) return false;
    update(() => mutating = true);
    try {
      PostDetailCache.shared.invalidatePost(inputs.initial.id);
      await actions.deleteComment(entry.id, expectedUid: ownerUid!);
      PostDetailCache.shared.invalidatePost(inputs.initial.id);
      if (!mounted) return false;
      lists[DetailTab.comments]!.entries.removeWhere((e) => e.id == entry.id);
      deletedCommentIds.value = {...deletedCommentIds.value, entry.id};
      final strings = AppLocalizations.of(context) ??
          lookupAppLocalizations(Localizations.localeOf(context));
      showAppToast(context, strings.commentDeleted, tone: AppToastTone.success);
      return true;
    } catch (error) {
      if (mounted) actionError(error);
      return false;
    } finally {
      if (mounted) update(() => mutating = false);
    }
  }

  void commentLikeChanged(String id, bool liked) {
    PostDetailCache.shared.invalidatePost(inputs.initial.id);
    if (mounted) commentLikes.value = {...commentLikes.value, id: liked};
  }

  Future<void> toggleLike(PostActionsApi api) async {
    if (mutating) return;
    final target = !(liked ?? false);
    update(() => mutating = true);
    try {
      await api.setLiked(inputs.initial.id, target);
      if (!mounted) return;
      update(() {
        likedOverride = target;
        likeWriteVersion++;
      });
      if (target) {
        likedAt = clock.now();
      } else {
        final previousLike = likedAt;
        likedAt = null;
        if (previousLike != null &&
            !FeedActionsSettings.longPressActions.value &&
            !FeedActionsSettings.showedLikeGuardHint &&
            clock.now().difference(previousLike) <=
                const Duration(seconds: 3) &&
            mounted) {
          FeedActionsSettings.markLikeGuardHintShown();
          final strings = AppLocalizations.of(context) ??
              lookupAppLocalizations(Localizations.localeOf(context));
          showAppToast(
            context,
            strings.feedLikeAccidentalTap,
            actionLabel: strings.composeGuardEnable,
            persist: false,
            onAction: () {
              unawaited(FeedActionsSettings.setLongPressActions(true));
              if (mounted) {
                showAppToast(
                  context,
                  strings.settingsEnabled,
                  tone: AppToastTone.success,
                );
              }
            },
          );
        }
      }
      await afterAction(DetailTab.likes);
    } catch (error) {
      if (mounted)
        showAppToast(
            context,
            ui(
                context,
                error is FeedException
                    ? error.displayMessage
                    : Copy.actionFailedCheckTheResultBeforeTrying),
            tone: AppToastTone.error);
    } finally {
      if (mounted) update(() => mutating = false);
    }
  }

  Future<void> toggleFavorite(PostActionsApi api) async {
    if (mutating) return;
    final store = localStore;
    final owner = store?.owner.value;
    final generation = store?.generation;
    final id = inputs.initial.id;
    bool current() =>
        mounted &&
        inputs.initial.id == id &&
        identical(localStore, store) &&
        store?.owner.value == owner &&
        store?.generation == generation;
    unawaited(AppHaptics.light(context));
    final target = !favorited;
    update(() => mutating = true);
    try {
      await api.setFavorited(id, target, expectedUid: owner);
      if (!current()) return;
      recordFavorite(target);
      showAppToast(
          context, ui(context, target ? Copy.bookmarked : Copy.bookmarkRemoved),
          tone: AppToastTone.success);
    } catch (error) {
      if (current()) {
        if (inferredFavoriteStateFromError(error) case final inferred?) {
          recordFavorite(inferred);
        }
        showAppToast(
            context,
            ui(
                context,
                error is FeedException
                    ? error.displayMessage
                    : Copy.unableToUpdateBookmarkTryAgain),
            tone: AppToastTone.error);
      }
    } finally {
      if (mounted) update(() => mutating = false);
    }
  }
}
