import 'dart:async';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';

import '../detail/original_post_draft.dart';
import '../diagnostics/diagnostic_log.dart';
import '../emoji/emoji_catalog_store.dart';
import '../feed/feed_list.dart';
import '../feed/feed_refresh_settings.dart';
import '../feed/home_boards.dart';
import '../feed/keyword_filters.dart';
import '../l10n/ui_text.dart';
import '../messages/messages_api.dart';
import '../messages/notifications/notification_runtime.dart';
import '../navigation/client_shell.dart';
import '../performance/background_work.dart';
import '../profile/subscription_store.dart';
import '../reading/offline_library_page.dart';
import '../reading/reading_store.dart';
import '../session/account_session.dart';
import '../session/saved_accounts_store.dart';
import '../session/sso_session_renewer.dart';
import '../session/web_session.dart';
import '../update/app_updater.dart';
import 'account_switching_helper.dart';
import 'board_catalog_cache.dart';
import 'desktop_session_coordinator.dart';
import 'discovery_coordinator.dart';
import 'feed_probe_state.dart';
import 'home_actions_coordinator.dart';
import 'home_feeds_coordinator.dart';
import 'mark_read_coordinator.dart';
import 'messages_coordinator.dart';
import 'official_settings_coordinator.dart';
import 'session_account_coordinator.dart';
import 'unread_notification_coordinator.dart';

class FeedProbePage extends StatefulWidget {
  const FeedProbePage(
      {super.key,
      required this.session,
      this.desktopSession,
      this.emojiStore,
      this.reading,
      this.draftsBox,
      this.savedAccounts,
      this.ssoVault,
      this.ssoRenewer,
      this.themeMode = ThemeMode.system,
      this.pureBlackDark = false,
      this.onPureBlackChanged,
      this.notifications,
      this.shellPreferences,
      this.filters,
      this.onThemeChanged});
  final NotificationRuntime? notifications;
  final ClientShellPreferences? shellPreferences;
  final KeywordFilters? filters;
  final WebSession session;
  final WebSession? desktopSession;
  final ReadingStore? reading;
  final DraftsBoxStore? draftsBox;
  final SavedAccountsStore? savedAccounts;
  final SsoCookieVault? ssoVault;
  final SilentSsoRenewer? ssoRenewer;
  final EmojiCatalogStore? emojiStore;
  final ThemeMode themeMode;
  final bool pureBlackDark;
  final Future<void> Function(bool)? onPureBlackChanged;
  final Future<void> Function(ThemeMode)? onThemeChanged;
  @override
  State<FeedProbePage> createState() => _FeedProbePageState();
}

abstract class FeedProbePageState extends FeedProbeState
    with
        BoardCatalogCoordinator,
        DesktopSessionCoordinator,
        HomeFeedsCoordinator,
        OfficialSettingsCoordinator,
        UnreadNotificationCoordinator,
        MarkReadCoordinator,
        SessionAccountCoordinator,
        AccountSwitchingHelper,
        DiscoveryCoordinator,
        MessagesCoordinator,
        HomeActionsCoordinator {}

class _FeedProbePageState extends FeedProbePageState {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_appUpdater.maybeCheckInBackground());
      widget.filters?.bindOfficial(officialFilters);
    });
    officialNotificationSettings.addListener(officialNotificationChanged);
    WidgetsBinding.instance.addObserver(this);
    widget.notifications?.pendingTap.addListener(notificationTapChanged);
    widget.notifications?.loadForegroundBaseline = loadNotificationBaseline;
    sessionFingerprint = mobileSession.loginFingerprint;
    mobileSession.addListener(onSessionChanged);
    desktopSession.addListener(onDesktopSessionChanged);
    accountSession.addListener(onAccountChanged);
    syncEmojiDesktopLoader();
    mobileSession.onAuthenticationRejected = () {
      if (mounted && !restoring && !changingSession) {
        unawaited(accountSession.recheck(DiagnosticTarget.requestRejected));
      }
    };
    desktopSession.onAuthenticationRejected = () {
      final uid = accountSession.verifiedUid;
      if (uid != null) unawaited(renewDesktopSession(uid));
      desktopAccountCheck = null;
      verifiedTimelineSession = null;
      DiagnosticLog.app.record(
          DiagnosticEvent.sessionCheck, DiagnosticOutcome.needsSession,
          target: DiagnosticTarget.requestRejected,
          source: DiagnosticSource.desktop);
    };
    timelinePageLimit.addListener(saveTimelineLimit);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Future<void> startRestore() async {
        if (widget.reading != null) await restoreTimelineLimit();
        if (mounted) await restore();
        if (mounted &&
            (!welcomeChecked || pendingWelcomeCheck) &&
            !changingSession) {
          unawaited(maybeShowWelcome());
        }
      }

      if (defaultTargetPlatform == TargetPlatform.iOS && useBackgroundWork) {
        startupTimers.add(Timer(const Duration(milliseconds: 380), () {
          if (mounted) unawaited(startRestore());
        }));
      } else {
        unawaited(startRestore());
      }
    });
  }

  @override
  void dispose() {
    _appUpdater.dispose();
    myCommentsScroll.dispose();
    resumeWork.cancel();
    for (final timer in startupTimers) {
      timer.cancel();
    }
    widget.notifications?.pendingTap.removeListener(notificationTapChanged);
    widget.notifications?.loadForegroundBaseline = null;
    widget.emojiStore?.desktopLoader = null;
    officialNotificationSettings.removeListener(officialNotificationChanged);
    officialNotificationSettings.dispose();
    officialPreferences.dispose();
    officialBlocking.dispose();
    officialFilters.dispose();
    followGroups.dispose();
    searchHistory.dispose();
    officialProfile.dispose();
    WidgetsBinding.instance.removeObserver(this);
    timelinePageLimit.dispose();
    unreadTimer?.cancel();
    cancelReminderClear();
    unawaited(guestCookies.stop().catchError((Object _) {}));
    for (final feed in allFeeds) {
      feed.dispose();
    }
    transport.close();
    desktopTransport.close();
    webIm.dispose();
    for (final store in subscriptionStores.values) {
      store.dispose();
    }
    newFollowersUnread.dispose();
    if (widget.draftsBox == null) draftsBox.dispose();
    ownedSsoRenewer?.dispose();
    accountSession.dispose();
    mobileSession.onAuthenticationRejected = null;
    mobileSession.removeListener(onSessionChanged);
    desktopSession.removeListener(onDesktopSessionChanged);
    desktopSession.onAuthenticationRejected = null;
    if (widget.desktopSession == null) desktopSession.dispose();
    super.dispose();
  }

  final _appUpdater = AppUpdateController();

  @override
  Widget build(BuildContext context) => !landingReady
      ? const Scaffold(body: Center(child: CircularProgressIndicator()))
      : ClientShell(
          appUpdater: _appUpdater,
          preferences: widget.shellPreferences,
          themeMode: widget.themeMode,
          onThemeChanged: widget.onThemeChanged,
          accountRestoring:
              accountSession.status == AccountStatus.restoring || restoring,
          accountUnavailable:
              accountSession.status == AccountStatus.unavailable,
          onRetryVerify: () =>
              unawaited(restore(returnToHome: false, reuseAccount: false)),
          accountStatus: switch (accountSession.status) {
            AccountStatus.restoring => Copy.restoringLogin,
            AccountStatus.authenticated => Copy.loggedIn,
            AccountStatus.expired => Copy.loginHasExpired,
            AccountStatus.guest => Copy.logInToSeePostsFromPeople,
            AccountStatus.unavailable => Copy.unableToVerifyLoginYourSavedLogin,
          },
          authenticated: !changingSession && accountSession.isLoggedIn,
          accountName: accountSession.name,
          accountProfile:
              accountSession.isLoggedIn ? accountSession.profile : null,
          defaultHomeFeed: defaultHomeFeed,
          homeNavigationRequest: homeNavigationRequest,
          navigationRequest: shellNavigationRequest,
          homeFeedSessionRevision: homeFeedSessionRevision,
          boards: boards,
          homeFeedOwner: messageUid,
          homeBoardCatalogPending: !boardCatalogResolved,
          onFeedSelected: (index) {
            final previous = activeFeed;
            activeFeed = index;
            if (previous != null && index != null && previous != index) {
              coldStartFeedPending = false;
              skippedColdStartFeed = null;
            }
            if (index == subscriptionsHomeBoardId && coldStartFeedPending) {
              coldStartFeedPending = false;
              if (!FeedRefreshSettings.autoRefreshOnColdStart.value) {
                skippedColdStartFeed = subscriptionsHomeBoardId;
              }
            }
            unawaited(ensureLoaded(allowStaleRefresh: previous != index));
          },
          onLogin: openSession,
          onSearch: openSearch,
          searchBuilder: buildSearchTab,
          onMessages: openShellMessages,
          pureBlackDark: widget.pureBlackDark,
          onPureBlackChanged: widget.onPureBlackChanged,
          onOfficialSettings:
              accountSession.isLoggedIn ? openOfficialSettings : null,
          onEditProfile: accountSession.isLoggedIn ? openOfficialProfile : null,
          officialBlocking: accountSession.isLoggedIn ? officialBlocking : null,
          backgroundNotifications: widget.notifications?.settings,
          onClearSearchHistory: searchHistory.clearAll,
          onNotificationSettings:
              widget.notifications == null ? null : openNotificationSettings,
          onOpenSetupWizard: () =>
              unawaited(openWelcomeWizard(fromSettings: true)),
          notificationFeedBuilder: buildNotificationFeed,
          chatsBuilder: buildChats,
          onMentions: () => openShellMessages(MessageKind.reposts),
          unread: visibleUnread,
          onMarkNotificationsRead: markNotificationsRead,
          notificationPreferences: officialNotificationSettings.preferences,
          onAccountLibrary: openAccountLibrary,
          timelinePageLimit: widget.reading == null ? null : timelinePageLimit,
          onRestoreTimelinePageLimit: restoreBackupPageLimit,
          backupSessionGeneration: () => mobileSession.generation,
          backupSubscriptions: messageUid == null
              ? null
              : subscriptionStores.putIfAbsent(
                  messageUid!, () => SubscriptionStore(uid: messageUid!)),
          readingStore: widget.reading,
          onOfflineLibrary: widget.reading?.owner.value == null
              ? null
              : () {
                  final store = widget.reading!;
                  final uid = store.owner.value;
                  if (uid == null) return;
                  Navigator.of(context).push<void>(MaterialPageRoute(
                      builder: (_) => OfflineLibraryPage(
                          store: store,
                          uid: uid,
                          api: detailApi,
                          includeHistory: true)));
                },
          onPeople: openMyPeople,
          onFollowGroups: openFollowGroups,
          onBoardPanelOpened: () => unawaited(discoverBoards(force: true)),
          onSubscriptions: openSubscriptions,
          onNewPost: openComposer,
          onSwitchAccount: openAccountSwitcher,
          accountPageBuilder: buildMyProfile,
          onProfile: openMyProfile,
          onClearSession: clearSession,
          onRefreshPage: (index) async {
            if (restoring || changingSession) return;
            if (index == null) {
              if (!accountSession.isLoggedIn ||
                  accountSession.status != AccountStatus.authenticated) {
                await restore();
              } else {
                setState(() {
                  chatSyncRevision++;
                  myProfileRefreshRevision++;
                });
              }
            } else if (index == subscriptionsHomeBoardId) {
              if (skippedColdStartFeed == index) skippedColdStartFeed = null;
              await subscriptionsTab.refresh();
            } else {
              if (skippedColdStartFeed == index) skippedColdStartFeed = null;
              final uid = messageUid;
              if (usesTimelinePersistence(index) &&
                  uid != null &&
                  widget.reading != null) {
                await restoreTimelineFor(index, uid);
                if (!mounted || uid != messageUid || changingSession) return;
              }
              refreshFollowedTopics(index);
              final newestFirst = FeedRefreshSettings.refreshOrder.value ==
                  FeedRefreshOrder.newestFirst;
              await boardFeed(index).refresh(snapToNewest: newestFirst);
            }
          },
          feedBuilder: (index, scroll) {
            feedScrolls[index] = scroll;
            return Builder(builder: (feedContext) {
              final topContentInset =
                  ClientShell.homeFeedTopInsetOf(feedContext);
              final bottomContentInset =
                  ClientShell.homeFeedBottomInsetOf(feedContext);
              if (index == subscriptionsHomeBoardId) {
                final page = subscriptionsPage(
                  scrollController: scroll,
                  topContentInset: topContentInset,
                  bottomContentInset: bottomContentInset,
                  autoRefreshOnInit:
                      FeedRefreshSettings.autoRefreshOnColdStart.value ||
                          (!coldStartFeedPending &&
                              skippedColdStartFeed != subscriptionsHomeBoardId),
                );
                if (page != null) return page;
              }
              return FeedList(
                topContentInset: topContentInset,
                header: followedTopicsHeader(index),
                onRefresh: () async {
                  if (index == subscriptionsHomeBoardId) return false;
                  if (skippedColdStartFeed == index)
                    skippedColdStartFeed = null;
                  final uid = messageUid;
                  if (usesTimelinePersistence(index) &&
                      uid != null &&
                      widget.reading != null) {
                    await restoreTimelineFor(index, uid);
                    if (!mounted || uid != messageUid || changingSession) {
                      return false;
                    }
                  }
                  refreshFollowedTopics(index);
                  return true;
                },
                bottomOverlayClearance: bottomContentInset,
                showFullTextLink: true,
                scrollController: scroll,
                controller: boardFeed(index),
                detailApi: detailApi,
                storageKey: 'feed-$messageUid-$index',
                sessionPending: restoring || changingSession,
                canStartGuestSession: boardAllowsGuest(index),
                hasSession:
                    index != subscriptionsHomeBoardId && boardHasSession(index),
                onOpenSession: () {
                  final uid = accountSession.verifiedUid;
                  if (accountSession.isLoggedIn &&
                      uid != null &&
                      (index == 2 ||
                          index == 3 ||
                          (boards[index]?.usesDesktop ?? false))) {
                    unawaited(reverifyDesktopForBoard(uid, index));
                    return;
                  }
                  unawaited(openSession());
                },
              );
            });
          },
        );
}
