import 'dart:async';
import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../detail/action_composer.dart';
import '../detail/original_post_draft.dart';
import '../detail/post_actions.dart';
import '../feed/account_library_api.dart';
import '../feed/account_library_page.dart';
import '../feed/feed_data.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../messages/messages_api.dart';
import '../navigation/tab_page_controller.dart';
import '../profile/new_followers_api.dart';
import '../profile/new_followers_page.dart';
import '../profile/profile_api.dart';
import '../profile/profile_page.dart';
import '../profile/profile_people_page.dart';
import '../profile/subscription_feed.dart';
import '../profile/subscription_store.dart';
import '../profile/subscriptions_page.dart';
import '../reading/reading_history.dart';
import '../search/search_api.dart';
import '../text/mention_links.dart';
import '../text/mention_profile_page.dart';
import '../ui/app_ui.dart';
import 'account_switching_helper.dart';
import 'discovery_coordinator.dart';
import 'feed_probe_state.dart';
import 'messages_coordinator.dart';
import 'official_settings_coordinator.dart';
import 'unread_notification_coordinator.dart';

mixin HomeActionsCoordinator
    on
        FeedProbeState,
        OfficialSettingsCoordinator,
        UnreadNotificationCoordinator,
        AccountSwitchingHelper,
        DiscoveryCoordinator,
        MessagesCoordinator {
  Future<void> openMention(MentionTarget target) async {
    await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => target.uid != null
            ? ProfilePage(
                uid: target.uid!,
                initialName: target.name,
                getJson: getSessionJson)
            : MentionProfilePage(
                target: target,
                getJson: getSessionJson,
                searchJson: searchJson,
                buildSearchPage: (query) => searchForCurrentAccount(query,
                    showHotSearch: false, initialKind: SearchKind.users),
                generation: () => mobileSession.generation,
                onOpenSession: openSession)));
  }

  final myCommentsScroll = ScrollController();
  int myProfileRefreshRevision = 0;

  /// The unified self-profile shown on the 「我的」 destination.
  Widget buildMyProfile(BuildContext context, ScrollController scroll,
      VoidCallback openSettings) {
    final uid = accountSession.uid;
    if (changingSession || uid == null || !accountSession.isLoggedIn) {
      return const SizedBox.shrink();
    }
    final strings = AppLocalizations.of(context)!;
    final store = widget.reading;
    return ProfilePage(
      key: ValueKey((
        'me',
        uid,
        mobileSession.generation,
        desktopSession.generation,
        widget.reading?.owner.value,
      )),
      uid: uid,
      getJson: getSessionJson,
      initialName: accountSession.profile?.name,
      initialAvatar: accountSession.profile?.avatar,
      scrollController: scroll,
      onOpenPeople: openMyPeople,
      onSwitchAccount: openAccountSwitcher,
      onOpenSettings: openSettings,
      onEditProfile: openOfficialProfile,
      onFollowGroups: openFollowGroups,
      newFollowers: visibleUnread.followers ?? 0,
      refreshRevision: myProfileRefreshRevision,
      selfTabs: [
        ProfileSelfTab(id: ProfileSelfTab.posts, label: strings.meTabPosts),
        ProfileSelfTab(
            id: 'comments',
            label: strings.meTabComments,
            builder: (context, _) => notificationFeed(
                context,
                MessageKind.comments,
                myCommentsScroll,
                CommentCategory.sent.index,
                enableReturnToReading: false)),
        ProfileSelfTab(
            id: 'likes',
            label: strings.meTabLikes,
            builder: (context, _) => AccountLibraryPage(
                uid: uid,
                api: libraryApi,
                detailApi: detailApi,
                onLogin: openSession,
                embeddedTab: AccountLibraryTab.likes)),
        ProfileSelfTab(
            id: 'favorites',
            label: strings.meTabFavorites,
            builder: (context, _) => AccountLibraryPage(
                uid: uid,
                api: libraryApi,
                detailApi: detailApi,
                onLogin: openSession,
                embeddedTab: AccountLibraryTab.favorites)),
        ProfileSelfTab(id: ProfileSelfTab.album, label: strings.meTabAlbum),
        if (store != null)
          ProfileSelfTab(
              id: 'history',
              label: strings.meTabHistory,
              builder: (context, active) => ReadingHistoryPage(
                  store: store,
                  uid: uid,
                  api: detailApi,
                  active: active,
                  embedded: true)),
      ],
    );
  }

  Future<void> openMyProfile() async {
    final uid = accountSession.uid;
    if (uid == null) {
      await openSession();
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => ProfilePage(
            uid: uid, getJson: getSessionJson, onOpenPeople: openMyPeople)));
  }

  bool _composerOpen = false;

  Future<bool> openComposer({DraftEntry? entry}) async {
    if (_composerOpen || restoring || changingSession) return false;
    final actions = PostActions.maybeOf(context);
    if (actions == null) return false;
    _composerOpen = true;
    final uid = draftOwner;
    final generation = mobileSession.generation;
    bool current() =>
        mounted &&
        !changingSession &&
        mobileSession.generation == generation &&
        draftOwner == uid;
    void requireCurrent() {
      if (!current()) {
        throw const FeedException(Copy.yourLoginHasChangedReopenTheComposer);
      }
    }

    DraftEntry? pickedInteraction;
    var cleanupFailed = false;
    var emptyExit = false;
    try {
      if (entry?.target case final target?) {
        final repost = entry!.kind == DraftKind.repost;
        final sent = await openInteractionComposer(
          context,
          actions: actions,
          title: repost
              ? Copy.repost
              : target.commentId != null
                  ? CopyMessage(Copy.replyTo, [target.quote?.author ?? ''])
                  : Copy.comment,
          target: target,
          draftEntry: entry,
          onDraftCleanupFailure: () => cleanupFailed = true,
          quoteBelow: repost,
          allowEmpty: repost,
          sendWithPhotoOptions: (text, photo, originalPhotos) {
            requireCurrent();
            if (uid == null) {
              throw const FeedException(Copy.logInToContinue,
                  needsSession: true);
            }
            if (repost)
              return actions.repost(target.postId, text,
                  photo: photo,
                  originalPhotos: originalPhotos,
                  expectedUid: uid);
            if (target.commentId case final commentId?) {
              return actions.reply(target.postId, commentId, text,
                  photo: photo, originalPhotos: originalPhotos);
            }
            return actions.comment(target.postId, text,
                photo: photo, originalPhotos: originalPhotos, expectedUid: uid);
          },
        );
        if (sent == true && !cleanupFailed && current()) {
          showAppToast(
              context,
              ui(
                  context,
                  repost
                      ? Copy.reposted
                      : target.commentId != null
                          ? Copy.replySent
                          : Copy.commentSent),
              tone: AppToastTone.success);
        }
        return false;
      }

      final store = draftsBox.pickerStore(uid);
      var recoveredMotionPhoto = false;
      if (entry == null) {
        try {
          final recovered = await store.recoverPicker(ImagePicker());
          final photos = <File>[];
          for (final photo in recovered.take(OriginalPostDraft.maxPhotos)) {
            if (!current()) return false;
            try {
              photos.add(await store.savePhoto(photo,
                  maxBytes: OriginalPostDraft.maxOriginalPhotoBytes,
                  onMotionPhotoStripped: () => recoveredMotionPhoto = true));
            } catch (_) {
              // Restore the usable files.
            }
          }
          if (photos.isNotEmpty && current()) {
            entry = await draftsBox.save(uid,
                kind: DraftKind.post,
                content: OriginalPostDraft(photos: photos));
          }
        } catch (_) {
          // Other drafts remain available if Android has no picker result.
        }
      }
      if (!mounted || !current()) return false;
      final sent = await Navigator.of(context).push<bool>(MaterialPageRoute(
        fullscreenDialog: true,
        builder: (composerContext) => ActionComposer(
          title: Copy.newPost,
          onEmptyExit: () => emptyExit = true,
          original: const OriginalPostDraft(),
          recoveredMotionPhoto: recoveredMotionPhoto,
          store: store,
          draftsBox: draftsBox,
          draftOwner: uid,
          draftEntry: entry,
          onDraftCleanupFailure: () => cleanupFailed = true,
          onPickInteractionDraft: (draft) {
            pickedInteraction = draft;
            Navigator.of(composerContext).pop();
          },
          isCurrent: current,
          sessionChanges: draftSessionChanges,
          checkPhotoAccess: uid == null
              ? null
              : () => actions.checkPhotoAccess(expectedUid: uid),
          getEntitySuggestions: uid == null
              ? null
              : (uri) async {
                  requireCurrent();
                  final result = await actions.getJson(uri);
                  requireCurrent();
                  return result;
                },
          sendOriginal: (draft) async {
            requireCurrent();
            if (uid == null || !accountSession.isLoggedIn) {
              throw const FeedException(Copy.logInToContinue,
                  needsSession: true);
            }
            await actions.publish(draft.text,
                photos: draft.photos,
                originalPhotos: draft.originalPhotos,
                visibility: draft.visibility,
                expectedUid: uid);
            if (mounted) {
              setState(() => myProfileRefreshRevision++);
            }
          },
        ),
      ));
      if (sent == true && !cleanupFailed && current()) {
        showAppToast(context, ui(context, Copy.postPublished),
            tone: AppToastTone.success);
      }
    } catch (_) {
      if (current()) {
        showAppToast(context, ui(context, Copy.unableToOpenDraftsTryAgainLater),
            tone: AppToastTone.error);
      }
    } finally {
      _composerOpen = false;
    }
    if (pickedInteraction != null && current()) {
      await openComposer(entry: pickedInteraction);
      return false;
    }
    return emptyExit && current();
  }

  Future<void> openMyPeople(
      [ProfilePeopleKind initialKind = ProfilePeopleKind.following]) async {
    if (!accountSession.isLoggedIn) await openSession();
    final uid = accountSession.uid;
    if (!mounted || !accountSession.isLoggedIn || uid == null) return;
    final mobile = mobileSession.generation;
    final desktop = desktopSession.generation;
    final seen = followerSeenFor(uid, mobile);
    bool current() => seen.isCurrent() && desktop == desktopSession.generation;
    Future<Map<String, dynamic>> getJson(Uri uri) async {
      await seen.ready;
      void check() {
        if (!current()) throw const FeedException(Copy.yourAccountHasChanged);
      }

      check();
      final json = await getSessionJson(uri);
      check();
      return json;
    }

    final api = NewFollowersApi(
        uid: uid,
        readUnreadCount: () => current() ? unread.followers : null,
        getJson: getJson);
    await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => ListenableBuilder(
              listenable: Listenable.merge(
                  [accountSession, mobileSession, desktopSession]),
              builder: (_, __) {
                if (!current()) {
                  return Scaffold(
                    appBar: const AppPageBar(
                        title: UiText(Copy.followingAndFollowers)),
                    body:
                        const Center(child: UiText(Copy.yourAccountHasChanged)),
                  );
                }
                return ProfilePeoplePage(
                  uid: uid,
                  getJson: getJson,
                  initialKind: initialKind,
                  newFollowersUnread: newFollowersUnread,
                  newFollowersBuilder: (_, active) => NewFollowersPage(
                    api: api,
                    embedded: true,
                    active: active,
                    refreshOnActivate: (newFollowersUnread.value ?? 0) > 0,
                    onFirstPageLoaded: (result) {
                      if (!current()) return;
                      setState(() => seen.observeFirstPage(result.followerIds));
                      newFollowersUnread.value = seen.visibleCount;
                    },
                    onFirstPageViewed: (result) {
                      if (!current()) return;
                      setState(() => seen.markViewed(result.followerIds,
                          requestedUnreadCount: result.requestedUnreadCount));
                      newFollowersUnread.value = seen.visibleCount;
                    },
                  ),
                );
              },
            )));
    await refreshUnread();
  }

  final subscriptionsTab = TabPageController();

  SubscriptionsPage? subscriptionsPage({
    ScrollController? scrollController,
    double topContentInset = 0,
    double bottomContentInset = 0,
    bool autoRefreshOnInit = true,
  }) {
    final uid = accountSession.uid;
    if (!mounted ||
        changingSession ||
        uid == null ||
        !accountSession.isLoggedIn) {
      return null;
    }
    final mobile = mobileSession.generation;
    final desktop = desktopSession.generation;
    bool current() =>
        mounted &&
        !changingSession &&
        accountSession.uid == uid &&
        accountSession.isLoggedIn &&
        mobileSession.generation == mobile &&
        desktopSession.generation == desktop;
    void checkSession() {
      if (!current()) {
        throw const FeedException(Copy.yourAccountHasChanged);
      }
    }

    return SubscriptionsPage(
      reading: widget.reading,
      key: ValueKey((uid, mobile, desktop)),
      embedded: scrollController != null,
      scrollController: scrollController,
      topContentInset: topContentInset,
      bottomContentInset: bottomContentInset,
      tabController: scrollController == null ? null : subscriptionsTab,
      isCurrentSession: current,
      store: subscriptionStores.putIfAbsent(
          uid, () => SubscriptionStore(uid: uid)),
      detailApi: detailApi,
      autoRefreshOnInit: autoRefreshOnInit,
      api: SubscriptionsApi(
        uid: uid,
        getJson: (uri) async {
          checkSession();
          final result =
              await SpecialFollowCache.read(uid, uri, (request) async {
            checkSession();
            final json = await getSessionJson(request);
            checkSession();
            return json;
          });
          checkSession();
          return result;
        },
        post: (uri, fields) async {
          checkSession();
          final result = await desktopTransport.postForm(uri, fields);
          SpecialFollowCache.invalidate(uid);
          ProfileMemoryCache.invalidate(uid);
          checkSession();
          return result;
        },
      ),
    );
  }

  Future<void> openSubscriptions() async {
    final page = subscriptionsPage();
    if (page == null) return;
    await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => ListenableBuilder(
              listenable: Listenable.merge(
                  [mobileSession, desktopSession, accountSession]),
              builder: (context, _) => page.isCurrentSession!()
                  ? page
                  : Scaffold(
                      appBar: AppPageBar(
                          title: Text(
                              AppLocalizations.of(context)!.subscriptions))),
            )));
  }

  Future<void> openAccountLibrary() async {
    if (restoring || changingSession) return;
    if (!accountSession.isLoggedIn) {
      await openSession();
      if (!mounted || !accountSession.isLoggedIn) return;
    }
    final uid = accountSession.uid!;
    final mobileGeneration = mobileSession.generation;
    final desktopGeneration = desktopSession.generation;
    var reopenAfterLogin = false;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (routeContext) => ListenableBuilder(
        listenable: Listenable.merge([mobileSession, desktopSession]),
        builder: (context, _) {
          if (mobileSession.generation != mobileGeneration ||
              desktopSession.generation != desktopGeneration) {
            return Scaffold(
              appBar: const AppPageBar(title: UiText(Copy.bookmarksAndLikes)),
              body: const Center(
                  child: UiText(Copy.yourLoginHasChangedGoBackAnd)),
            );
          }
          return AccountLibraryPage(
            uid: uid,
            api: libraryApi,
            detailApi: detailApi,
            onLogin: () {
              reopenAfterLogin = true;
              Navigator.of(routeContext).pop();
            },
          );
        },
      ),
    ));
    if (mounted && reopenAfterLogin) {
      await openSession();
      if (mounted && accountSession.isLoggedIn) await openAccountLibrary();
    }
  }
}
