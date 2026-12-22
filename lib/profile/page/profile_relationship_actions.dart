import 'dart:async';
import '../../detail/post_actions.dart';
import '../../feed/feed_data.dart';
import '../../feed/keyword_filters.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../ui/app_ui.dart';
import '../profile_api.dart';
import '../subscription_feed.dart';
import 'profile_filter_and_menus.dart';
import 'profile_page_controller.dart';

extension ProfileRelationshipActions on ProfilePageController {
  Future<void> loadFollowState() async {
    final request = ++followRequest;
    final actions = followActions;
    if (!isSessionCurrent || actions == null || restricted) return;
    try {
      final state = await profileApi.cached(widget.uid, 'follow',
          () => actions.readFollowState(widget.uid, readProfile: headerJson));
      if (isSessionCurrent && request == followRequest) {
        update(() => currentFollowState = state);
      }
    } catch (_) {
      if (isSessionCurrent && request == followRequest) {
        update(() => currentFollowState = null);
      }
    }
  }

  Future<void> changeFollow() async {
    final state = currentFollowState;
    final actions = followActions;
    final following = state?.profile.isFollowing;
    if (changingFollow ||
        blocking ||
        restricted ||
        actions == null ||
        state == null ||
        following == null ||
        state.owner == widget.uid) return;
    update(() => changingFollow = true);
    ++followRequest;
    try {
      if (following) {
        final confirmed = await showAppConfirmDialog(
          context,
          title: ui(context, Copy.unfollowUserQuestion),
          destructive: true,
          cancelLabel: ui(context, Copy.cancel),
          confirmLabel: ui(context, Copy.unfollowUser),
        );
        if (!isSessionCurrent || confirmed != true) return;
      }
      headerReads.clear();
      final result = await actions.setFollowing(widget.uid, !following,
          expectedUid: state.owner, expectedFollowing: following);
      ProfileMemoryCache.invalidate(state.owner, widget.uid);
      SpecialFollowCache.invalidate(state.owner);
      if (!isSessionCurrent) return;
      update(() {
        currentFollowState = result;
        userProfile = result.profile;
      });
      if (!following) unawaited(AppHaptics.light(context));
      final strings = AppLocalizations.of(context)!;
      showAppToast(
          context,
          following
              ? strings.superTopicUnfollowed
              : strings.superTopicFollowing,
          tone: AppToastTone.success);
    } catch (error) {
      if (!isSessionCurrent) return;
      update(() => currentFollowState = null);
      showAppToast(
          context,
          ui(
              context,
              error is FeedException
                  ? error.displayMessage
                  : Copy.followResultUnconfirmed),
          tone: AppToastTone.error);
      if (!stopsFetch(error)) unawaited(loadFollowState());
    } finally {
      if (isSessionCurrent) update(() => changingFollow = false);
    }
  }

  Future<void> loadBlockState() {
    final request = ++blockRequest;
    final actions = followActions;
    return blockRead = () async {
      if (!isSessionCurrent || actions?.desktopGetJson == null) return;
      try {
        final state = await profileApi.cached(widget.uid, 'block',
            () => actions!.readBlockState(widget.uid, readProfile: headerJson));
        if (!isSessionCurrent || request != blockRequest) return;
        update(() {
          blockState = state;
          blocked = state.blocked == true;
        });
        if (restricted) feed.reset();
      } catch (_) {
        // Missing permission or a failed read cannot establish a block.
      }
    }();
  }

  Future<void> changeBlock(PostActionsApi actions,
      {bool unblock = false}) async {
    if (!isSessionCurrent || blocking || changingFollow) return;
    final strings = AppLocalizations.of(context)!;
    update(() => blocking = true);
    ++blockRequest;
    try {
      // Capture the owner before confirmation, and recheck before submitting.
      final state = await actions.readBlockState(widget.uid);
      if (!isSessionCurrent) return;
      final confirmed = await confirmBlock(strings, unblock);
      if (!isSessionCurrent || confirmed != true) return;
      headerReads.clear();
      if (unblock) {
        await actions.unblockUser(uid: widget.uid, expectedOwner: state.owner);
      } else {
        await actions.blockUser(widget.uid, expectedOwner: state.owner);
      }
      ProfileMemoryCache.invalidate(state.owner, widget.uid);
      SpecialFollowCache.invalidate(state.owner);
      if (!isSessionCurrent) return;
      update(() {
        blocked = !unblock;
        blockState = ProfileBlockState(
            owner: state.owner, blocked: !unblock, blockedBy: state.blockedBy);
      });
      showAppToast(
          context, unblock ? strings.userUnblocked : strings.userBlocked,
          tone: AppToastTone.success);
      feed.reset();
      if (unblock) {
        await load();
        unawaited(loadFollowState());
      }
    } catch (error) {
      if (isSessionCurrent)
        showAppToast(
            context,
            ui(
                context,
                error is FeedException
                    ? error.displayMessage
                    : Copy.weiboBlockUnavailable),
            tone: AppToastTone.error);
    } finally {
      if (isSessionCurrent) update(() => blocking = false);
    }
  }

  Future<void> muteAccount(KeywordFilters filters) async {
    final strings = AppLocalizations.of(context)!;
    final muted = filters.accounts.containsKey(widget.uid);
    try {
      if (muted) {
        await filters.unmuteAccount(widget.uid);
      } else {
        await filters.muteAccount(
            widget.uid, userProfile?.name ?? widget.initialName ?? widget.uid);
      }
      ProfileMemoryCache.invalidate(profileOwner, widget.uid);
      if (mounted)
        showAppToast(context,
            muted ? strings.filterAccountUnmuted : strings.filterAccountMuted,
            tone: AppToastTone.success);
    } catch (_) {
      if (mounted)
        showAppToast(context, strings.filterSaveFailed,
            tone: AppToastTone.error);
    }
  }
}
