import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../detail/edit_history.dart' show EditHistoryStore;
import '../diagnostics/diagnostic_log.dart';
import '../feed/feed_data.dart';
import '../feed/floating_video_overlay.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../profile/profile_api.dart';
import '../profile/subscription_feed.dart';
import '../session/account_session.dart';
import '../session/account_switcher.dart';
import '../session/app_mutation_bus.dart';
import '../session/saved_accounts_store.dart';
import '../session/session_page.dart';
import '../session/web_session.dart';
import '../ui/app_ui.dart';
import 'board_catalog_cache.dart';
import 'desktop_session_coordinator.dart';
import 'feed_probe_state.dart';
import 'official_settings_coordinator.dart';
import 'session_account_coordinator.dart';
import 'unread_notification_coordinator.dart';

mixin AccountSwitchingHelper
    on
        FeedProbeState,
        DesktopSessionCoordinator,
        OfficialSettingsCoordinator,
        UnreadNotificationCoordinator,
        SessionAccountCoordinator {
  Future<void> _clearLoginPauses() async {
    await Future.wait([
      mobileSession.requests.clearAuthRateLimit(),
      desktopSession.requests.clearAuthRateLimit()
    ]);
  }

  Future<SavedAccount?> _saveCurrentAccount(
      {bool duringHandoff = false}) async {
    final uid = accountSession.verifiedUid;
    final fingerprint = mobileSession.loginFingerprint;
    final mobile = mobileSession.generation,
        desktop = desktopSession.generation;
    if (uid == null || fingerprint == null) return null;
    bool current() =>
        mounted &&
        (!changingSession || duringHandoff) &&
        accountSession.verifiedUid == uid &&
        mobileSession.generation == mobile &&
        desktopSession.generation == desktop &&
        mobileSession.loginFingerprint == fingerprint;
    if (!current()) return null;

    var desktopVerified = false;
    try {
      desktopVerified = await verifyDesktopOwner(uid);
    } catch (_) {
      // A cold-start desktop failure can be retried after the next restore.
      if (desktopAccountCheck?.generation == desktop) {
        desktopAccountCheck = null;
      }
      final saved = await savedAccounts.load().catchError((Object error) {
        if (!duringHandoff) throw error;
        return <SavedAccount>[];
      });
      final existing = saved.where((account) => account.uid == uid).firstOrNull;
      final desktopFingerprint = desktopSession.loginFingerprint;
      desktopVerified = desktopFingerprint != null &&
          existing != null &&
          WebSession.fingerprint(existing.desktopCookies) == desktopFingerprint;
    }
    if (!current()) return null;
    final account = SavedAccount(
      uid: uid,
      screenName: accountSession.name ?? '',
      avatarUrl: accountSession.profile?.avatar,
      mobileCookies: mobileSession.exportCookies(),
      desktopCookies: desktopVerified ? desktopSession.exportCookies() : [],
      ssoCookies: await ssoVault.captureFromNative(),
      loginFingerprint: fingerprint,
      updatedAt: DateTime.now(),
    );
    try {
      await savedAccounts.upsert(account, isCurrent: current);
    } catch (_) {
      if (!duringHandoff) rethrow;
      // A verified in-memory snapshot can still restore a cancelled handoff.
    }
    return current() ? account : null;
  }

  Future<SavedAccount?> _saveHandoffAccount() async {
    try {
      final saved = await _saveCurrentAccount(duringHandoff: true);
      if (saved != null) return saved;
      final fingerprint = mobileSession.loginFingerprint;
      final uid = offlineMessageFingerprint != null &&
              offlineMessageFingerprint == fingerprint
          ? offlineMessageUid
          : null;
      if (uid != null && fingerprint != null && mobileSession.hasCookies) {
        final accounts = await savedAccounts.load();
        final existing = accounts
            .where((a) => a.uid == uid && a.loginFingerprint == fingerprint)
            .firstOrNull;
        if (existing != null) return existing;
        return SavedAccount(
          uid: uid,
          screenName: accountSession.name ?? '',
          avatarUrl: accountSession.profile?.avatar,
          mobileCookies: mobileSession.exportCookies(),
          desktopCookies: desktopSession.exportCookies(),
          ssoCookies: await ssoVault.readStored(),
          loginFingerprint: fingerprint,
          updatedAt: DateTime.now(),
        );
      }
      return null;
    } catch (_) {
      // A missing or unserializable backup must not interrupt authentication.
      return null;
    }
  }

  void refreshSavedAccount() {
    if (!restoring && !changingSession && accountSession.isLoggedIn) {
      unawaited(
          _saveCurrentAccount().then<void>((_) {}, onError: (Object _) {}));
    }
  }

  Future<void> openAccountSwitcher() async {
    if (changingSession || restoring) return;
    try {
      final accounts = await savedAccounts.load();
      if (!mounted || changingSession || restoring) return;
      final choice = await showAccountSwitcher(context,
          accounts: accounts,
          activeUid: accountSession.isLoggedIn ? accountSession.uid : null);
      if (!mounted || choice == null) return;
      if (choice.account case final account?) {
        if (!accountSession.isLoggedIn || accountSession.uid != account.uid) {
          await _switchAccount(account);
        }
      } else {
        await openSession();
      }
    } catch (_) {
      _showAccountSwitchError();
    }
  }

  void _showAccountSwitchError() {
    if (mounted && !welcomeOpen) {
      final strings = AppLocalizations.of(context) ??
          lookupAppLocalizations(Localizations.localeOf(context));
      showAppToast(context, strings.accountSwitchFailed,
          tone: AppToastTone.error);
    }
  }

  void resetEditHistoryOwner(String? uid, String? previousUid) {
    final store = EditHistoryStore.instance;
    if (uid == null) {
      // The store adopts legacy archives on first assignment. Associate them
      // with the outgoing owner before clearing them for a signed-out viewer.
      store.resetForOwner(previousUid ?? 'unverified');
    }
    store.resetForOwner(uid ?? 'signed-out');
  }

  Future<void> _prepareAccountHandoff() {
    final previousUid = displayedUid;
    FloatingVideoManager.instance.close();
    resetEditHistoryOwner(null, previousUid);
    resumeWork.cancel();
    otherSavedFingerprintsClear();
    coldStartFeedPending = false;
    skippedColdStartFeed = null;
    widget.reading?.owner.value = null;
    AppMutationBus.instance.reset();
    restoreAttempt++;
    accountSession.invalidate();
    messageCache.invalidate();
    return Future.wait<void>([
      guestCookies.stop(),
      ssoVault.clear(),
      saveMessageOwner(null),
      _suspendNotificationsForLogout(),
      for (final uid in _pendingLogoutCacheOwners.toList())
        _deleteLogoutOwnerCaches(uid),
    ]);
  }

  Future<void> _activateSavedAccount(SavedAccount account,
      {Future<void>? beforeClear}) async {
    ssoRenewer.resetCooldown();
    await loginSessions.activate(
      [account.mobileCookies, account.desktopCookies],
      beforeClear: beforeClear,
    );
    if (!mounted) return;
    await ssoVault.restoreToNative(account.ssoCookies);
    if (!mounted) return;
    // Verify the UID again on the server before any account state is exposed.
    await accountSession.restore(expectedUid: account.uid);
    if (!accountSession.isLoggedIn ||
        accountSession.uid != account.uid ||
        mobileSession.loginFingerprint == null) {
      throw const FeedException(Copy.loginIdentityNotVerified);
    }
    await desktopSession.restore();
    await _pairSelectedDesktop(account.uid);
    await _clearLoginPauses();
  }

  Future<void> _pairSelectedDesktop(String uid) async {
    if (desktopSession.loginFingerprint == null) return;
    final bool verified;
    try {
      verified = await verifyDesktopOwner(uid);
    } catch (_) {
      // Preserve existing desktop credentials across transient network/HTTP
      // failures; only wipe them on a confirmed UID mismatch.
      return;
    }
    if (verified) return;
    // Keep the verified mobile login when the desktop credential cannot be
    // associated with the selected user.
    await loginSessions.activate([mobileSession.exportCookies(), []]);
    await Future.wait([
      accountSession.restore(expectedUid: uid),
      desktopSession.restore(),
    ]);
    if (!accountSession.isLoggedIn) {
      throw const FeedException(Copy.loginIdentityNotVerified);
    }
  }

  Future<void> _switchAccount(SavedAccount target) async {
    if (changingSession || restoring) return;
    changingSession = true;
    cancelReminderClear();
    SavedAccount? outgoing;
    var handoffStarted = false;
    var switched = false;
    try {
      outgoing = await _saveHandoffAccount();
      if (!mounted) return;
      handoffStarted = true;
      final preparation = _prepareAccountHandoff();
      await _activateSavedAccount(target, beforeClear: preparation);
      switched = true;
    } catch (_) {
      if (handoffStarted) await _recoverAccountHandoff(outgoing);
      _showAccountSwitchError();
    } finally {
      changingSession = false;
    }
    if (mounted && handoffStarted) {
      await restore(
          returnToHome: switched, reuseAccount: accountSession.isLoggedIn);
    }
    if (mounted && pendingWelcomeCheck && !changingSession) {
      unawaited(maybeShowWelcome().catchError((Object _) {}));
    }
  }

  Future<void> _recoverAccountHandoff(SavedAccount? outgoing) async {
    if (!mounted) return;
    if (outgoing != null) {
      try {
        await loginSessions.activate(
          [outgoing.mobileCookies, outgoing.desktopCookies],
        );
        if (!mounted) return;
        ssoRenewer.resetCooldown();
        await ssoVault.restoreToNative(outgoing.ssoCookies);
        if (!mounted) return;
        final restored = await Future.wait([
          mobileSession.restore(),
          desktopSession.restore(),
        ]);
        if (!mounted) return;
        final mobileRestored = restored[0] &&
            !mobileSession.restoreFailed &&
            mobileSession.loginFingerprint != null;
        final desktopRestored = !desktopSession.restoreFailed &&
            (outgoing.desktopCookies.isEmpty || restored[1]);
        if (mobileRestored && desktopRestored) {
          lastAccountConfig = null;
          await accountSession.restore(expectedUid: outgoing.uid);
          if (!mounted) return;
          if (accountSession.isLoggedIn &&
              accountSession.uid == outgoing.uid &&
              mobileSession.loginFingerprint != null) {
            await _pairSelectedDesktop(outgoing.uid);
            return;
          }
          final probe = lastAccountConfig;
          final rejected = probe != null &&
              probe.generation == mobileSession.generation &&
              (probe.needsSession ||
                  (probe.serverUid != null && probe.serverUid != outgoing.uid));
          if (accountSession.status == AccountStatus.unavailable && !rejected) {
            if (outgoing.loginFingerprint == mobileSession.loginFingerprint) {
              await saveMessageOwner(outgoing.uid);
            }
            return;
          }
        }
      } catch (_) {
        // The secure snapshot remains available in the switcher.
      }
    }
    await ssoVault.clear().catchError((Object _) {});
    await Future.wait([mobileSession.clear(), desktopSession.clear()])
        .catchError((Object _) => <void>[]);
  }

  Future<void> openSession() async {
    if (changingSession) return;
    changingSession = true;
    cancelReminderClear();
    var completedLogin = false;
    var handoffStarted = false;
    SavedAccount? outgoing;
    final span = DiagnosticLog.app
        .begin(DiagnosticEvent.login, source: DiagnosticSource.mobile);
    try {
      outgoing = await _saveHandoffAccount();
      if (!mounted) return;
      handoffStarted = true;
      final preparation = _prepareAccountHandoff();
      await loginSessions.replace(() async {
        if (!mounted) return;
        final route = MaterialPageRoute<bool>(
          builder: (_) => SessionPage(
            session: mobileSession,
            desktopFallback: desktopSession,
          ),
        );
        completedLogin = await Navigator.of(context).push(route) == true;
        await route.completed;
      }, beforeClear: preparation);
      if (!mounted) return;
      if (completedLogin) {
        ssoRenewer.resetCooldown();
        await ssoVault.captureFromNative();
        await accountSession.restore();
        await desktopSession.restore();
        final uid = accountSession.verifiedUid;
        if (uid == null) {
          throw const FeedException(Copy.loginIdentityNotVerified);
        }
        await _pairSelectedDesktop(uid);
        await _clearLoginPauses();
        await _saveHandoffAccount();
      } else {
        await _recoverAccountHandoff(outgoing);
      }
      span.finish(completedLogin
          ? DiagnosticOutcome.authenticated
          : DiagnosticOutcome.cancelled);
    } catch (_) {
      completedLogin = false;
      if (handoffStarted) await _recoverAccountHandoff(outgoing);
      span.finish(DiagnosticOutcome.failed);
      _showAccountSwitchError();
    } finally {
      changingSession = false;
    }
    if (mounted && handoffStarted) {
      weiboApi.clearChannels();
      await restore(
          returnToHome: completedLogin,
          reuseAccount: accountSession.isLoggedIn);
      final uid = accountSession.verifiedUid;
      if (completedLogin &&
          uid != null &&
          desktopSession.loginFingerprint == null) {
        unawaited(renewDesktopSession(uid).catchError((Object _) => false));
      }
    }
    if (mounted && pendingWelcomeCheck && !changingSession) {
      unawaited(maybeShowWelcome().catchError((Object _) {}));
    }
  }

  final _pendingLogoutCacheOwners = <String>{};

  Future<void> _deleteLogoutOwnerCaches(String uid) async {
    ProfileMemoryCache.invalidate(uid);
    SpecialFollowCache.invalidate(uid);
    await Future.wait([
      searchHistory.clear(uid),
      followerSeenStore.clear(uid),
      BoardCatalogCache.clear(uid),
      followGroups.clearCache(uid),
      officialFilters.clearCache(uid),
      messageCache.clear(owner: uid),
      if (widget.reading case final store?) store.clearAccount(uid),
    ]);
    _pendingLogoutCacheOwners.remove(uid);
  }

  Future<void> clearSession() async {
    if (changingSession) return;
    final fingerprint = mobileSession.loginFingerprint;
    final settingsUid = accountSession.verifiedUid ??
        messageUid ??
        (fingerprint != null && fingerprint == offlineMessageFingerprint
            ? offlineMessageUid
            : null);
    changingSession = true;
    cancelReminderClear();
    var handoffStarted = false;
    try {
      if (settingsUid != null) {
        await savedAccounts.remove(settingsUid);
        _pendingLogoutCacheOwners.add(settingsUid);
      }
      if (!mounted) return;
      handoffStarted = true;
      final preparation = _prepareAccountHandoff();
      await Future.wait([
        mobileSession.clear(beforeClear: preparation),
        desktopSession.clear(beforeClear: preparation),
      ]);
      if (mounted)
        showAppToast(context, ui(context, Copy.youHaveBeenLoggedOutLocalFeed),
            tone: AppToastTone.success);
    } catch (_) {
      if (mounted)
        showAppToast(context, ui(context, Copy.unableToClearYourLoginPleaseTry),
            tone: AppToastTone.error);
    } finally {
      changingSession = false;
    }
    if (mounted && handoffStarted) await restore();
    if (mounted && pendingWelcomeCheck && !changingSession) {
      unawaited(maybeShowWelcome().catchError((Object _) {}));
    }
  }

  Future<void> _suspendNotificationsForLogout() async {
    try {
      await widget.notifications
          ?.suspend(waitForPlatform: false)
          .timeout(const Duration(seconds: 3));
    } catch (_) {
      DiagnosticLog.app.record(
          DiagnosticEvent.notificationCheck, DiagnosticOutcome.unavailable,
          target: DiagnosticTarget.identity);
      rethrow;
    }
  }
}
