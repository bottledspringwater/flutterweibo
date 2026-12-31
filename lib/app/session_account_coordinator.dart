import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../diagnostics/diagnostic_log.dart';
import '../feed/floating_video_overlay.dart';
import '../feed/home_boards.dart';
import '../messages/notifications/notification_platform.dart';
import '../messages/unread_counts.dart';
import '../messages/unread_freshness.dart';
import '../onboarding/welcome_page.dart';
import '../performance/background_work.dart';
import '../session/account_session.dart';
import 'board_catalog_cache.dart';
import 'feed_probe_state.dart';
import 'home_feeds_coordinator.dart';
import 'official_settings_coordinator.dart';
import 'unread_notification_coordinator.dart';

mixin SessionAccountCoordinator
    on
        FeedProbeState,
        BoardCatalogCoordinator,
        HomeFeedsCoordinator,
        OfficialSettingsCoordinator,
        UnreadNotificationCoordinator {
  Future<void> openSession();
  void refreshSavedAccount();
  void resetEditHistoryOwner(String? uid, String? previousUid);

  Future<bool> _hasLocalCredentials() async {
    if (mobileSession.loginFingerprint != null || offlineMessageUid != null) {
      return true;
    }
    try {
      final saved = await savedAccounts.load();
      if (saved.isNotEmpty) return true;
    } catch (_) {
      // Ignore storage errors when checking saved accounts.
    }
    return false;
  }

  Future<void> maybeShowWelcome({bool alreadyConfirmed = false}) async {
    if (welcomeOpen) return;
    if (changingSession || ModalRoute.of(context)?.isCurrent != true) {
      pendingWelcomeCheck = true;
      return;
    }
    var shouldShow = alreadyConfirmed;
    if (!shouldShow) {
      final hasCredentials = await _hasLocalCredentials();
      if (!mounted || welcomeOpen) return;
      if (changingSession || ModalRoute.of(context)?.isCurrent != true) {
        pendingWelcomeCheck = true;
        return;
      }
      shouldShow = await WelcomeOnboarding.shouldShow(
        isLoggedIn: accountSession.isLoggedIn,
        hasLocalCredentials: hasCredentials,
      );
      welcomeChecked = true;
    }
    if (!shouldShow || !mounted || welcomeOpen) return;
    if (changingSession || ModalRoute.of(context)?.isCurrent != true) {
      pendingWelcomeCheck = true;
      return;
    }
    await openWelcomeWizard();
  }

  Future<void> openWelcomeWizard({bool fromSettings = false}) async {
    if (!mounted || welcomeOpen) return;
    if (!fromSettings &&
        (changingSession || ModalRoute.of(context)?.isCurrent != true)) {
      pendingWelcomeCheck = true;
      return;
    }
    welcomeOpen = true;
    pendingWelcomeOnStartup = false;
    pendingWelcomeCheck = false;
    final notifications = widget.notifications;
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => WelcomePage(
            isLoggedIn: () => accountSession.isLoggedIn,
            onLogin: openSession,
            fromSettings: fromSettings,
            checkNotificationPermission: notifications == null
                ? null
                : () => notifications.delivery.granted(),
            requestNotificationPermission: notifications == null
                ? null
                : () => notifications.delivery.requestPermission(),
            checkNotificationEnabled: notifications == null
                ? null
                : () async {
                    final prefs = notifications.settings.preferences ??
                        await notifications.store.read();
                    return prefs.enabled;
                  },
            enableNotifications: notifications == null
                ? null
                : () => notifications.settings.setEnabled(true),
            openNotificationSettings: notifications?.delivery
                    is NotificationPlatform
                ? (notifications!.delivery as NotificationPlatform).openSettings
                : null,
          ),
        ),
      );
    } finally {
      welcomeOpen = false;
      pendingWelcomeOnStartup = false;
    }
    if (!mounted) return;
    final landing = switch (accountSession.status) {
      AccountStatus.authenticated => 3,
      AccountStatus.guest => 1,
      _ => messageUid == null ? defaultHomeFeed : 3,
    };
    final shouldShowShell = !landingReady;
    final shouldStartServices = deferredLandingServices;
    deferredLandingServices = false;
    if (shouldShowShell || landing != defaultHomeFeed) {
      setState(() {
        defaultHomeFeed = landing;
        if (shouldShowShell) {
          landingReady = true;
          homeFeedSessionRevision++;
        }
      });
    }
    if (shouldStartServices && !restoring && !changingSession) {
      _startLandingServices(restoreAttempt);
    }
    bindNotificationIdentity();
    if (mounted && landingReady && !restoring && !welcomeOpen) {
      notificationTapChanged();
    }
    if (notifications != null &&
        !accountSession.isLoggedIn &&
        !changingSession) {
      unawaited(notifications.reconcile().catchError((Object _) {}));
    }
  }

  Future<void> restore(
      {bool returnToHome = false, bool reuseAccount = false}) async {
    if (!mounted || changingSession) return;
    final operation =
        _restoreSession(returnToHome: returnToHome, reuseAccount: reuseAccount);
    restoreFuture = operation;
    try {
      await operation;
    } finally {
      if (identical(restoreFuture, operation)) restoreFuture = null;
    }
  }

  Future<void> _restoreSession(
      {required bool returnToHome, required bool reuseAccount}) async {
    final attempt = ++restoreAttempt;
    final span = DiagnosticLog.app.begin(DiagnosticEvent.sessionRestore);
    if (!restoring) setState(() => restoring = true);
    final identity = offlineMessageUid == null
        ? readMessageOwner(attempt)
        : Future<void>.value();
    final welcomeFlags = welcomeChecked ? null : WelcomeOnboarding.readFlags();
    if (reuseAccount) {
      await identity;
    } else {
      final account = accountSession.restore(
          reason: !landingReady
              ? DiagnosticTarget.coldStart
              : returnToHome
                  ? DiagnosticTarget.loginCompleted
                  : DiagnosticTarget.manualCheck,
          onLocalRestored: () =>
              _prepareOfflineLanding(attempt, identity, welcomeFlags),
          matchesSavedAccount: () =>
              offlineMessageFingerprint != null &&
              offlineMessageFingerprint == mobileSession.loginFingerprint);
      await Future.wait([
        account,
        desktopSession.restore(),
        identity,
      ]);
    }
    if (!mounted || attempt != restoreAttempt) {
      span.finish(DiagnosticOutcome.cancelled);
      return;
    }
    final uid = messageUid;
    widget.reading?.owner.value = uid;
    final landing = switch (accountSession.status) {
      AccountStatus.authenticated => 3,
      AccountStatus.guest => 1,
      _ => uid == null ? defaultHomeFeed : 3,
    };
    span.finish(
        switch (accountSession.status) {
          AccountStatus.authenticated => DiagnosticOutcome.authenticated,
          AccountStatus.guest => DiagnosticOutcome.guest,
          AccountStatus.expired => DiagnosticOutcome.expired,
          _ => DiagnosticOutcome.unavailable,
        },
        target: landing == 3 ? DiagnosticTarget.latest : DiagnosticTarget.hot);
    setState(() {
      if (returnToHome && accountSession.isLoggedIn && !welcomeOpen) {
        homeNavigationRequest++;
      }
      defaultHomeFeed = landing;
      if (!welcomeOpen && !pendingWelcomeOnStartup) {
        landingReady = true;
      }
      restoring = false;
      homeFeedSessionRevision++;
    });
    if (accountSession.isLoggedIn &&
        (offlineMessageUid != uid ||
            offlineMessageFingerprint != mobileSession.loginFingerprint)) {
      unawaited(saveMessageOwner(uid));
    }
    officialNotificationSettings.accountChanged();
    officialAccountChanged();
    bindNotificationIdentity();
    if (mounted && landingReady && !restoring && !welcomeOpen) {
      notificationTapChanged();
    }
    refreshSavedAccount();
    syncEmojiDesktopLoader();
    if (!welcomeOpen && !pendingWelcomeOnStartup) {
      _startLandingServices(attempt);
    } else {
      deferredLandingServices = true;
    }
  }

  void _startLandingServices(int attempt) {
    final uid = messageUid;
    if (uid != null &&
        widget.shellPreferences?.needsHomeBoardCatalog(uid) == true &&
        !boardCatalogResolved) {
      if (accountSession.isLoggedIn) {
        unawaited(discoverBoards());
      } else {
        setState(() => boardCatalogResolved = true);
      }
    }
    if (!startupServicesPending) {
      unawaited(discoverBoards());
      _startLandingUnread();
      _refreshLandingEmoji();
      return;
    }
    for (final timer in startupTimers) {
      timer.cancel();
    }
    startupTimers.clear();

    void schedule(int milliseconds, VoidCallback work) {
      final timer =
          scheduleStartupTask(Duration(milliseconds: milliseconds), () {
        if (mounted && attempt == restoreAttempt && !changingSession) work();
      });
      if (timer != null) startupTimers.add(timer);
    }

    schedule(1200, () {
      final currentUid = messageUid;
      if (currentUid == null ||
          widget.shellPreferences?.needsHomeBoardCatalog(currentUid) == true ||
          boards.length <= homeBoards.length) {
        unawaited(discoverBoards());
      }
    });
    schedule(2500, _startLandingUnread);
    schedule(6000, () {
      if (widget.filters != null) unawaited(officialFilters.syncAccount());
    });
    schedule(7500, () => unawaited(officialNotificationSettings.refresh()));
    schedule(9000, () {
      startupServicesPending = false;
      startupTimers.clear();
      if (unreadTimer?.isActive != true) _startLandingUnread();
      syncEmojiDesktopLoader();
    });
  }

  void _startLandingUnread() {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (accountSession.isLoggedIn &&
        (lifecycle == null || lifecycle == AppLifecycleState.resumed)) {
      resumeUnread();
    } else {
      unreadTimer?.cancel();
    }
  }

  void syncEmojiDesktopLoader() {
    final emojiStore = widget.emojiStore;
    if (emojiStore == null) return;
    if (accountSession.isLoggedIn && desktopSession.hasCookies) {
      emojiStore.desktopLoader = () => desktopTransport.getJson(
            Uri.https('weibo.com', '/ajax/statuses/config'),
            backgroundDecode: true,
          );
    } else {
      emojiStore.desktopLoader = null;
    }
  }

  void _refreshLandingEmoji() {
    syncEmojiDesktopLoader();
    final emojiStore = widget.emojiStore;
    if (emojiStore != null && emojiStore.desktopLoader != null) {
      unawaited(emojiStore.ensureDesktopFresh());
    }
  }

  Future<void> _prepareOfflineLanding(int attempt, Future<void> identity,
      Future<({bool seen, bool inProgress})?>? welcomeFlags) async {
    await identity;
    final restoredFingerprint = mobileSession.loginFingerprint;
    if (restoredFingerprint != null &&
        (offlineMessageUid == null ||
            offlineMessageFingerprint != restoredFingerprint)) {
      await readMessageOwner(attempt);
    }
    if (!mounted ||
        attempt != restoreAttempt ||
        changingSession ||
        accountSession.status != AccountStatus.restoring) return;
    final uid = messageUid;
    // The saved owner must match the restored credential. Cookie presence alone
    // does not prove login: visitors can have cookies too. This only chooses a
    // landing page and cache owner; requests still require server verification.
    if (uid != null) widget.reading?.owner.value = uid;
    if (!welcomeChecked) {
      final flags = welcomeFlags == null ? null : await welcomeFlags;
      if (!mounted ||
          attempt != restoreAttempt ||
          changingSession ||
          accountSession.status != AccountStatus.restoring) return;
      var shouldShow = false;
      if (flags != null && !flags.seen) {
        if (flags.inProgress) {
          shouldShow = true;
        } else {
          final hasCredentials = accountSession.isLoggedIn ||
              mobileSession.loginFingerprint != null ||
              offlineMessageUid != null ||
              await _hasLocalCredentials();
          if (!mounted ||
              attempt != restoreAttempt ||
              changingSession ||
              accountSession.status != AccountStatus.restoring) return;
          if (hasCredentials) {
            unawaited(WelcomeOnboarding.markSeen());
          } else {
            shouldShow = true;
            unawaited(WelcomeOnboarding.markInProgress());
          }
        }
      }
      welcomeChecked = true;
      if (shouldShow) {
        pendingWelcomeOnStartup = true;
        unawaited(maybeShowWelcome(alreadyConfirmed: true));
        return;
      }
    }
    if (welcomeOpen || pendingWelcomeOnStartup) return;
    if (uid != null ||
        (!mobileSession.hasCookies && !mobileSession.restoreFailed)) {
      setState(() {
        if (!landingReady || uid != null) {
          final landing = uid == null ? 1 : 3;
          defaultHomeFeed = landing;
          landingReady = true;
        }
      });
    }
  }

  void onDesktopSessionChanged() {
    officialNotificationSettings.accountChanged();
    officialAccountChanged();
    if (observedDesktopGeneration != desktopSession.generation) {
      resumeWork.cancel();
      observedDesktopGeneration = desktopSession.generation;
      verifiedTimelineSession = null;
      lastBoardDiscovery = null;
      feeds[2].reset();
      feeds[3].reset();
      for (final entry in boardFeeds.entries) {
        if (boards[entry.key]?.usesDesktop == true) entry.value.reset();
      }
    }
    final fingerprint = desktopSession.loginFingerprint;
    if (desktopCredentialsFingerprint != fingerprint) {
      desktopCredentialsFingerprint = fingerprint;
      refreshSavedAccount();
    }
    syncEmojiDesktopLoader();
    if (accountSession.isLoggedIn &&
        desktopSession.hasCookies &&
        !startupServicesPending &&
        !changingSession) {
      _refreshLandingEmoji();
    }
    if (mounted) setState(() {});
  }

  void onAccountChanged() {
    if (accountSession.isLoggedIn && accountSession.uid != null)
      mobileSession.requestScope?.verified(accountSession.uid!);
    officialNotificationSettings.accountChanged();
    officialAccountChanged();
    if (!startupServicesPending && !foregroundRecheck && !changingSession) {
      unawaited(officialNotificationSettings.refresh());
    }
    bindNotificationIdentity();
    final readingOwner = widget.reading?.owner.value;
    if (readingOwner != messageUid) {
      if (messageUid != null && accountSession.isLoggedIn && !restoring) {
        widget.reading?.owner.value = messageUid;
      } else if (readingOwner != null) {
        widget.reading!.owner.value = null;
        feeds[3].reset();
      }
    }
    if (!changingSession &&
        accountSession.isLoggedIn &&
        (offlineMessageUid != accountSession.uid ||
            offlineMessageFingerprint != mobileSession.loginFingerprint)) {
      unawaited(saveMessageOwner(accountSession.uid));
    }
    if (displayedUid != accountSession.uid) {
      resumeWork.cancel();
      unreadTimer?.cancel();
      final previousUid = displayedUid;
      displayedUid = accountSession.uid;
      if (!changingSession && previousUid != null) {
        FloatingVideoManager.instance.close();
      }
      if (!changingSession || displayedUid != null) {
        resetEditHistoryOwner(displayedUid, previousUid);
      }
      boardDiscovery++;
      discovering = false;
      lastBoardDiscovery = null;
      boards = homeBoards;
      boardCatalogResolved = false;
      freshUnread = UnreadFreshness();
      unread = const UnreadCounts();
      unreadFailures = 0;
      unreadRetryAfter = null;
      followerSeen = null;
      newFollowersUnread.value = null;
      for (final feed in allFeeds) {
        if (feed.readingOwner != null && feed.readingOwner == messageUid)
          continue;
        feed.reset();
      }
      weiboApi.clearChannels();
    }
    if (!accountSession.isLoggedIn) {
      unreadTimer?.cancel();
    } else if (!restoring &&
        !foregroundRecheck &&
        !startupServicesPending &&
        !changingSession &&
        unreadTimer?.isActive != true) {
      final lifecycle = WidgetsBinding.instance.lifecycleState;
      if (lifecycle == null || lifecycle == AppLifecycleState.resumed) {
        resumeUnread();
      }
    }
    refreshSavedAccount();
    syncEmojiDesktopLoader();
    if (mounted) setState(() {});
  }

  void onSessionChanged() {
    officialNotificationSettings.accountChanged();
    officialAccountChanged();
    if (sessionGeneration != mobileSession.generation) {
      resumeWork.cancel();
      sessionGeneration = mobileSession.generation;
      followerSeen = null;
      newFollowersUnread.value = null;
      freshUnread = UnreadFreshness();
      unread = const UnreadCounts();
      verifiedTimelineSession = null;
      lastBoardDiscovery = null;
      for (final feed in allFeeds) {
        feed.reset();
      }
      weiboApi.clearChannels();
    }
    final fingerprint = mobileSession.loginFingerprint;
    if (sessionFingerprint != fingerprint) {
      sessionFingerprint = fingerprint;
      if (accountSession.isLoggedIn &&
          !changingSession &&
          fingerprint != null) {
        bindNotificationIdentity();
        unawaited(saveMessageOwner(accountSession.uid));
        if (!restoring) refreshSavedAccount();
      }
    }
    if (mounted) setState(() {});
  }
}
