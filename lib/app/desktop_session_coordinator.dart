import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../feed/feed_controller.dart';
import '../feed/feed_data.dart';
import '../feed/feed_refresh_settings.dart';
import '../l10n/ui_text.dart';
import '../session/session_page.dart';
import 'board_catalog_cache.dart';
import 'feed_probe_state.dart';

mixin DesktopSessionCoordinator on FeedProbeState, BoardCatalogCoordinator {
  FeedController boardFeed(int id);
  void refreshSavedAccount();

  Future<bool> verifyDesktopOwner(String uid) {
    final fingerprint = desktopSession.loginFingerprint;
    if (fingerprint == null) return Future.value(false);
    final generation = desktopSession.generation;
    final cached = desktopAccountCheck;
    if (cached != null &&
        cached.uid == uid &&
        cached.generation == generation &&
        cached.fingerprint == fingerprint) {
      return cached.verified;
    }
    late final Future<bool> verified;
    verified = desktopTransport
        .getJson(
      Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'}),
      restoreSession: false,
    )
        .then((json) {
      requireSuccess(json);
      final ok = '${json['data']}' == uid &&
          desktopSession.loginFingerprint == fingerprint &&
          desktopSession.generation == generation;
      if (ok) desktopSession.requestScope?.verified(uid);
      if (!ok && identical(desktopAccountCheck?.verified, verified)) {
        desktopAccountCheck = null;
      }
      return ok;
    }, onError: (Object error, StackTrace stack) {
      if (identical(desktopAccountCheck?.verified, verified)) {
        desktopAccountCheck = null;
      }
      Error.throwWithStackTrace(error, stack);
    });
    desktopAccountCheck = (
      uid: uid,
      generation: generation,
      fingerprint: fingerprint,
      verified: verified
    );
    return verified;
  }

  final _desktopRenewals = <String, Future<bool>>{};
  bool _reverifyingDesktop = false;

  Future<bool> renewDesktopSession(String uid) {
    final mobile = mobileSession.generation;
    bool current() =>
        mounted &&
        !restoring &&
        !changingSession &&
        accountSession.isLoggedIn &&
        accountSession.verifiedUid == uid &&
        mobileSession.generation == mobile;
    if (!current()) return Future.value(false);
    return _desktopRenewals.putIfAbsent(uid, () async {
      try {
        final pauseRevision = desktopSession.requests.pauseRevision;
        if (!await ssoRenewer.renewDesktop(uid) || !current()) return false;
        await _desktopVerified(uid, authPauseRevision: pauseRevision);
        return current();
      } finally {
        _desktopRenewals.remove(uid);
      }
    });
  }

  Future<void> _desktopVerified(String uid, {int? authPauseRevision}) async {
    desktopSession.requestScope?.verified(uid);
    desktopAccountCheck = null;
    verifiedTimelineSession = null;
    await desktopSession.requests
        .clearAuthRateLimit(upToRevision: authPauseRevision);
    if (mounted && !changingSession && accountSession.verifiedUid == uid)
      refreshSavedAccount();
  }

  Future<void> reverifyDesktopForWebIm(String uid) async {
    final mobile = mobileSession.generation;
    bool current() =>
        mounted &&
        !changingSession &&
        accountSession.verifiedUid == uid &&
        mobileSession.generation == mobile;
    if (_reverifyingDesktop || !current()) return;
    _reverifyingDesktop = true;
    try {
      ssoRenewer.resetCooldown();
      final renewed = await renewDesktopSession(uid);
      var desktopAlreadyValid = renewed && current();
      if (!desktopAlreadyValid &&
          current() &&
          desktopSession.loginFingerprint != null) {
        try {
          desktopAlreadyValid = await verifyDesktopOwner(uid);
        } catch (_) {
          desktopAlreadyValid = false;
        }
      }
      if (desktopAlreadyValid && current()) {
        try {
          await webIm.verifyAccount(uid);
          return;
        } on FeedException catch (error) {
          if (!error.needsSession) return;
        } on Object catch (_) {
          return;
        }
      }
      if (!current()) return;
      await ssoVault.restoreToNative();
      if (!current()) return;
      final pauseRevision = desktopSession.requests.pauseRevision;
      final route = MaterialPageRoute<bool>(
          builder: (_) => SessionPage(
              session: desktopSession,
              expectedUid: uid,
              autoReturn: true,
              verifyWebIm: desktopAlreadyValid));
      final completed = await Navigator.of(context).push(route);
      await route.completed;
      if (completed != true || !current()) return;
      await ssoVault.captureFromNative();
      if (!current()) return;
      await desktopSession.restore();
      if (current() &&
          !desktopSession.restoreFailed &&
          desktopSession.loginFingerprint != null)
        await _desktopVerified(uid, authPauseRevision: pauseRevision);
    } finally {
      _reverifyingDesktop = false;
    }
  }

  Future<void> reverifyDesktopForBoard(String uid, int index) async {
    final mobile = mobileSession.generation;
    bool current() =>
        mounted &&
        !changingSession &&
        accountSession.verifiedUid == uid &&
        mobileSession.generation == mobile;
    if (_reverifyingDesktop || !current()) return;
    _reverifyingDesktop = true;
    try {
      ssoRenewer.resetCooldown();
      final renewed = await renewDesktopSession(uid);
      var verified = renewed && current();
      if (!verified && current() && desktopSession.loginFingerprint != null) {
        try {
          verified = await verifyDesktopOwner(uid);
        } catch (_) {
          verified = false;
        }
      }
      if (!verified && current()) {
        await ssoVault.restoreToNative();
        if (!current()) return;
        final pauseRevision = desktopSession.requests.pauseRevision;
        final route = MaterialPageRoute<bool>(
            builder: (_) => SessionPage(
                session: desktopSession, expectedUid: uid, autoReturn: true));
        final completed = await Navigator.of(context).push(route);
        await route.completed;
        if (completed != true || !current()) return;
        await ssoVault.captureFromNative();
        if (!current()) return;
        await desktopSession.restore();
        if (current() &&
            !desktopSession.restoreFailed &&
            desktopSession.loginFingerprint != null) {
          await _desktopVerified(uid, authPauseRevision: pauseRevision);
          verified = true;
        }
      }
      if (verified && current()) {
        unawaited(boardFeed(index).refresh(
            snapToNewest: FeedRefreshSettings.refreshOrder.value ==
                FeedRefreshOrder.newestFirst));
        unawaited(discoverBoards(force: true));
      }
    } finally {
      _reverifyingDesktop = false;
    }
  }

  Future<bool> renewDesktopRead(
      FeedException error, String uid, int mobile) async {
    if (!error.needsSession ||
        error.rateLimited ||
        error.effectiveKind == FeedErrorKind.accountChanged ||
        error.displayMessage == Copy.yourAccountHasChanged ||
        !mounted ||
        changingSession ||
        accountSession.uid != uid ||
        mobileSession.generation != mobile) return false;
    return renewDesktopSession(uid);
  }
}
