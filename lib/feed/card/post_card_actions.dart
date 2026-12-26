import 'dart:async';

import 'package:clock/clock.dart';
import 'package:material_ui/material_ui.dart';

import '../../detail/action_composer.dart';
import '../../detail/post_action_button.dart';
import '../../detail/post_actions.dart';
import '../../detail/post_detail_api.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../performance/fast_patterns.dart';
import '../../sharing/share_content.dart';
import '../../sharing/share_menu.dart';
import '../../ui/app_ui.dart';
import '../feed_actions_settings.dart';
import '../feed_data.dart';
import '../post_card.dart';

/// Repost / comment / like row of a [PostCard], plus its optimistic counters.
///
/// The counters live on the card state (not a child widget) so they survive
/// action-row visibility toggles exactly as before the module split.
mixin PostCardActions on State<PostCard> {
  /// The card's resolved post (audience, pin and favorite applied).
  WeiboPost get post;

  bool _busy = false;
  bool? _liked;
  DateTime? _likedAt;
  int? _likes;
  int _commentsAdded = 0;
  int _repostsAdded = 0;

  /// Called from `didUpdateWidget` when the source post object changed.
  void resetPostActions(PostCard oldWidget) {
    _liked = null;
    if (oldWidget.post.id != widget.post.id) _likedAt = null;
    _likes = null;
    _commentsAdded = 0;
    _repostsAdded = 0;
  }

  Future<void> _act(PostActionsApi api, PostAction action) async {
    if (_busy) return;
    final getJson = widget.getJson;
    final id = post.id;
    final generation = api.generation?.call();
    bool current() =>
        mounted && post.id == id && api.generation?.call() == generation;
    setState(() => _busy = true);
    try {
      if (action == PostAction.like) {
        final liked = _liked ?? post.liked;
        final count = _likes ?? post.likes;
        if (!current()) return;
        // If neither desktop nor mobile returned an explicit like flag,
        // treat the displayed unliked button as false: `/api/attitudes/create`
        // is idempotent on Weibo, so it will never accidentally unlike a post.
        final target = !(liked ?? false);
        await api.setLiked(id, target);
        if (current()) {
          setState(() {
            _liked = target;
            _likes = (count + (target ? 1 : -1)).clamp(0, count + 1);
          });
          if (target) {
            _likedAt = clock.now();
          } else {
            _maybeShowLikeGuardHint();
          }
        }
        return;
      }

      final repost = action == PostAction.repost;
      var effectivePost = post;
      if (repost &&
          getJson != null &&
          (post.canRepost == null ||
              (post.retweet != null && post.isLongText))) {
        final detail = await PostDetailApi(getJson: getJson).fetchPost(id);
        if (!current()) return;
        if (detail.canRepost == false) {
          throw const FeedException(Copy.repostingIsUnavailableForThisPost2);
        }
        effectivePost = detail.post;
      }
      if (!current()) return;
      final sent = await openInteractionComposer(
        context,
        actions: api,
        title: action.label,
        target:
            DraftTarget(postId: id, quote: ComposerQuote.post(effectivePost)),
        quoteBelow: repost,
        allowEmpty: repost,
        initialText: repost ? repostChainPrefix(effectivePost) : '',
        cursorAtStart: repost && effectivePost.retweet != null,
        offerLongPressGuard: true,
        sendWithPhotoOptions: (text, photo, originalPhotos) {
          if (!current()) {
            throw const FeedException(
                Copy.yourLoginHasChangedReopenTheComposer2);
          }
          return repost
              ? api.repost(id, text,
                  photo: photo, originalPhotos: originalPhotos)
              : api.comment(id, text,
                  photo: photo, originalPhotos: originalPhotos);
        },
      );
      if (sent == true && current()) {
        setState(() {
          if (repost) {
            _repostsAdded++;
          } else {
            _commentsAdded++;
          }
        });
        showAppToast(
            context, ui(context, repost ? Copy.reposted : Copy.commentSent),
            tone: AppToastTone.success);
      }
    } catch (error) {
      if (current()) {
        showAppToast(
            context,
            ui(
                context,
                error is FeedException
                    ? error.displayMessage
                    : Copy.actionFailedCheckTheResultBeforeTrying),
            tone: AppToastTone.error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _maybeShowLikeGuardHint() {
    final likedAt = _likedAt;
    _likedAt = null;
    if (likedAt == null ||
        FeedActionsSettings.longPressActions.value ||
        FeedActionsSettings.showedLikeGuardHint ||
        clock.now().difference(likedAt) > const Duration(seconds: 3) ||
        !mounted) {
      return;
    }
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

  Widget buildPostActions(BuildContext context) {
    final api = PostActions.maybeOf(context);
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    Widget row(bool longPressActions) {
      VoidCallback? press(PostAction action) =>
          api == null || _busy || !isPositiveNumericId(post.id)
              ? null
              : () => _act(api, action);
      void showLongPressHint() =>
          showAppToast(context, strings.longPressToRepostAndCommentHint);
      return Row(
        children: [
          Expanded(
            child: PostActionButton(
              action: PostAction.repost,
              count: post.reposts + _repostsAdded,
              longPress: longPressActions,
              onShortTap: longPressActions ? showLongPressHint : null,
              onPressed:
                  post.canRepost == false ? null : press(PostAction.repost),
            ),
          ),
          Expanded(
            child: PostActionButton(
              action: PostAction.comment,
              count: post.comments + _commentsAdded,
              longPress: longPressActions,
              onShortTap: longPressActions ? showLongPressHint : null,
              onPressed: press(PostAction.comment),
            ),
          ),
          Expanded(
            child: PostActionButton(
              action: PostAction.like,
              count: _likes ?? post.likes,
              liked: _liked ?? post.liked ?? false,
              label: (_liked ?? post.liked) == true ? null : Copy.likes,
              longPress: longPressActions,
              onShortTap: longPressActions ? showLongPressHint : null,
              onPressed: press(PostAction.like),
            ),
          ),
          if (widget.detailLayout)
            ShareButton(
              getJson: widget.getJson,
              content: ShareContent.validId(post.id)
                  ? ShareContent.post(post)
                  : null,
            ),
        ],
      );
    }

    return ValueListenableBuilder<bool>(
      valueListenable: FeedActionsSettings.longPressActions,
      builder: (_, longPressActions, __) => row(longPressActions),
    );
  }
}
