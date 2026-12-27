import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../detail/post_actions.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../reading/reading_store.dart';
import '../../sharing/share_content.dart';
import '../../sharing/share_menu.dart';
import '../../ui/app_ui.dart';
import '../batch_media_saver.dart';
import '../feed_data.dart';
import '../keyword_filters.dart';
import '../saved_image_tracker.dart';
import '../post_card.dart';

enum _FeedCardAction { notInterested, bookmark, saveAllImages, share, block }

/// Long-press card menu and bookmark (favorite) override bookkeeping of a
/// [PostCard].
mixin PostCardBookmarks on State<PostCard> {
  /// The card's resolved post (audience, pin and favorite applied).
  WeiboPost get post;
  Future<WeiboPost?> hydrateTargetMedia(WeiboPost target);

  /// The reading store the card currently listens to.
  ReadingStore? get audienceStore;

  bool _menuOpen = false;
  (PostActionsApi?, int?)? _bookmarkSession;
  final _bookmarkOverrides = <String, bool>{};

  void clearBookmarkOverrides() => _bookmarkOverrides.clear();

  void removeBookmarkOverride(String id) => _bookmarkOverrides.remove(id);

  /// Drops overrides contradicted by the store. Returns whether any changed.
  bool pruneBookmarkOverrides(Map<String, PostFavorite> states) {
    if (_bookmarkOverrides.isEmpty) return false;
    final before = _bookmarkOverrides.length;
    if (states.isEmpty) {
      _bookmarkOverrides.clear();
    } else {
      _bookmarkOverrides.removeWhere((id, value) {
        final state = states[id];
        return state != null && state.favorited != value;
      });
    }
    return _bookmarkOverrides.length != before;
  }

  bool favoritedFor(WeiboPost target) {
    if (_bookmarkOverrides[target.id] case final override?) return override;
    final favorite = audienceStore?.favorites.value[target.id];
    if (favorite != null &&
        favorite.observedAt > (target.favoritedObservedAt ?? 0)) {
      return favorite.favorited;
    }
    return target.favorited ??
        (target.id == widget.post.id
            ? widget.metadataFallback?.favorited
            : null) ??
        false;
  }

  void _recordFavorite(String id, bool favorited) {
    setState(() => _bookmarkOverrides[id] = favorited);
    final store = audienceStore;
    if (store?.owner.value case final uid?) {
      store!.recordFavorite(uid, id, favorited);
    }
  }

  VoidCallback? longPressOptions(WeiboPost post) {
    if (widget.detailLayout || !ShareContent.validId(post.id)) return null;
    return () => unawaited(_showCardMenu(post));
  }

  Future<void> _showCardMenu(WeiboPost target) async {
    if (_menuOpen) return;
    _menuOpen = true;
    try {
      final cardId = post.id;
      final strings = AppLocalizations.of(context) ??
          lookupAppLocalizations(const Locale('zh'));
      final api = PostActions.maybeOf(context);
      final generation = api?.generation?.call();
      final desktopGeneration = api?.desktopGeneration?.call();
      final store = audienceStore;
      final owner = store?.owner.value;
      final storeGeneration = store?.generation;
      final bookmarkSession = (api, generation);
      if (_bookmarkSession != bookmarkSession) {
        _bookmarkSession = bookmarkSession;
        _bookmarkOverrides.clear();
      }
      final filters = KeywordFilterScope.of(context);
      final favorited = favoritedFor(target);
      var targetImages = collectPostOriginalImages(target);
      final expectedImageCount = target.videos.isEmpty
          ? math.max(targetImages.length, target.totalMediaCount)
          : targetImages.length;
      final onNotInterested =
          target.id == cardId ? widget.onNotInterested : null;

      unawaited(AppHaptics.medium(context));
      final choice = await showAppActionSheet<_FeedCardAction>(
        context,
        actions: [
          if (onNotInterested != null)
            AppSheetAction(
              value: _FeedCardAction.notInterested,
              label: strings.feedNotInterested,
              icon: Icons.thumb_down_outlined,
            ),
          AppSheetAction(
            value: _FeedCardAction.bookmark,
            hapticOnSelect: false,
            label: favorited ? strings.removeBookmark : strings.bookmark,
            icon: favorited ? Icons.bookmark : Icons.bookmark_border,
            highlighted: favorited,
            enabled: api != null && widget.canBookmark,
          ),
          if (expectedImageCount >= 2)
            AppSheetAction(
              value: _FeedCardAction.saveAllImages,
              label: strings.mediaSaveAllOriginalsCount(expectedImageCount),
              icon: Icons.collections_outlined,
            ),
          AppSheetAction(
            value: _FeedCardAction.share,
            label: strings.share,
            icon: Icons.ios_share_outlined,
          ),
          AppSheetAction(
            value: _FeedCardAction.block,
            label: strings.feedBlock,
            icon: Icons.block_outlined,
            enabled: filters != null,
          ),
        ],
      );
      bool current() =>
          mounted && post.id == cardId && api?.generation?.call() == generation;
      if (choice == null || !current()) return;
      switch (choice) {
        case _FeedCardAction.notInterested:
          final submit = widget.onNotInterested;
          if (submit == null) return;
          final toastContext = Navigator.of(context).context;
          try {
            await submit();
            if (toastContext.mounted && api?.generation?.call() == generation) {
              showAppToast(toastContext, strings.feedNotInterestedSaved,
                  tone: AppToastTone.success);
            }
          } catch (_) {
            if (current()) {
              showAppToast(context,
                  ui(context, Copy.actionFailedCheckTheResultBeforeTrying),
                  tone: AppToastTone.error);
            }
          }
        case _FeedCardAction.bookmark:
          bool bookmarkCurrent() =>
              current() &&
              identical(audienceStore, store) &&
              store?.owner.value == owner &&
              store?.generation == storeGeneration &&
              api?.desktopGeneration?.call() == desktopGeneration;
          if (!widget.canBookmark || !bookmarkCurrent()) return;
          try {
            unawaited(AppHaptics.light(context));
            await api!.setFavorited(target.id, !favorited);
            if (bookmarkCurrent()) {
              _recordFavorite(target.id, !favorited);
              showAppToast(
                context,
                favorited ? strings.bookmarkRemoved : strings.bookmarked,
                tone: AppToastTone.success,
              );
            }
          } catch (error) {
            if (bookmarkCurrent()) {
              if (inferredFavoriteStateFromError(error) case final inferred?) {
                _recordFavorite(target.id, inferred);
              }
              showAppToast(
                context,
                error is FeedException
                    ? ui(context, error.displayMessage)
                    : strings.unableToUpdateBookmarkTryAgain,
                tone: AppToastTone.error,
              );
            }
          }
        case _FeedCardAction.saveAllImages:
          if (target.hasTruncatedMedia) {
            final hydrated = await hydrateTargetMedia(target);
            if (!mounted ||
                !current() ||
                !identical(audienceStore, store) ||
                store?.owner.value != owner ||
                store?.generation != storeGeneration) return;
            if (hydrated != null)
              targetImages = collectPostOriginalImages(hydrated);
          }
          await saveAllOriginalImages(context, targetImages);
        case _FeedCardAction.share:
          await showShareMenu(context, ShareContent.post(target),
              getJson: widget.getJson);
        case _FeedCardAction.block:
          await showPostBlockMenu(context, filters!, target);
      }
    } finally {
      _menuOpen = false;
    }
  }
}
