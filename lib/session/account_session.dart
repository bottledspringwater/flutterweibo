import '../performance/fast_patterns.dart';
import '../l10n/copy.dart';
import 'dart:async';
import 'dart:io' show IOException;
import 'package:flutter/foundation.dart';
import 'web_session.dart';
import '../profile/profile_api.dart';
import '../diagnostics/diagnostic_log.dart';
import '../feed/feed_data.dart';

enum AccountStatus { restoring, guest, authenticated, unavailable, expired }

class AccountSession extends ChangeNotifier {
  AccountSession(
      {required this.session,
      required this.getJson,
      this.fetchName,
      this.silentRenew,
      this.wasRenewTransient,
      this.knownUid,
      this.fetchProfile,
      this.diagnostics,
      DateTime Function()? now})
      : _now = now ?? DateTime.now {
    _observedGeneration = session.generation;
    session.addListener(_onSessionChanged);
  }
  final WebSession session;
  final Future<Map<String, dynamic>> Function(Uri) getJson;
  AccountStatus status = AccountStatus.restoring;
  String? uid;
  String? name;
  UserProfile? profile;
  final Future<UserProfile> Function(String uid)? fetchProfile;
  final Future<String> Function(String uid)? fetchName;
  final Future<bool> Function(String expectedUid)? silentRenew;
  final bool Function()? wasRenewTransient;
  final String? Function()? knownUid;
  final DiagnosticLog? diagnostics;
  final DateTime Function() _now;
  DateTime? _lastCheck;
  DateTime? _lastRejectionCheck;
  Future<void>? _pending;
  int _request = 0;

  Future<void> recheck(DiagnosticTarget reason, {bool force = false}) {
    final pending = _pending;
    if (pending != null) return pending;
    if (_disposed ||
        status == AccountStatus.expired ||
        (!isLoggedIn && status != AccountStatus.unavailable)) {
      return Future.value();
    }
    final interval = reason == DiagnosticTarget.foreground
        ? const Duration(minutes: 5)
        : const Duration(seconds: 30);
    final last = reason == DiagnosticTarget.requestRejected
        ? _lastRejectionCheck
        : _lastCheck;
    if (!force && last != null && _now().difference(last) < interval) {
      return Future.value();
    }
    if (reason == DiagnosticTarget.requestRejected) {
      _lastRejectionCheck = _now();
    }
    return restore(reason: reason);
  }

  late int _observedGeneration;
  int? _verifiedGeneration;
  bool _disposed = false;
  bool get isLoggedIn =>
      status == AccountStatus.authenticated &&
      _verifiedGeneration == session.generation;

  /// An identity previously verified for the current generation remains
  /// available for account-scoped cache reads during an offline recheck.
  String? get verifiedUid => (_verifiedGeneration == session.generation &&
          (status == AccountStatus.authenticated ||
              status == AccountStatus.unavailable))
      ? uid
      : null;

  void _onSessionChanged() {
    if (_observedGeneration != session.generation) {
      _observedGeneration = session.generation;
      invalidate();
    }
  }

  Future<void> restore({
    Future<void> Function()? onLocalRestored,
    DiagnosticTarget? reason,
    bool Function()? matchesSavedAccount,
    String? expectedUid,
  }) {
    final pending = _pending;
    if (pending != null && onLocalRestored == null && expectedUid == null) {
      return pending;
    }
    late final Future<void> operation;
    operation =
        _restore(onLocalRestored, reason, matchesSavedAccount, expectedUid)
            .whenComplete(() {
      if (identical(_pending, operation)) _pending = null;
    });
    return _pending = operation;
  }

  Future<void> _restore(
      Future<void> Function()? onLocalRestored,
      DiagnosticTarget? reason,
      bool Function()? matchesSavedAccount,
      String? expectedUid) async {
    final request = ++_request;
    final generation = session.generation;
    _observedGeneration = generation;
    bool current() =>
        !_disposed && request == _request && generation == session.generation;
    var transientRenewal = false;
    final wasKnown = status == AccountStatus.expired || uid != null;
    final span = diagnostics?.begin(DiagnosticEvent.sessionCheck,
        target: reason ?? DiagnosticTarget.manualCheck,
        source: DiagnosticSource.mobile);
    if (!isLoggedIn && status != AccountStatus.expired) {
      status = AccountStatus.restoring;
      notifyListeners();
    }
    try {
      var ready = await session.restore();
      if (!current()) return;
      // Let the UI restore its local landing before waiting for the network.
      await onLocalRestored?.call();
      if (!current()) return;
      final candidateUid = expectedUid ?? uid ?? knownUid?.call();
      var triedSilentRenew = false;
      var renewed = false;
      Future<bool> tryRenew() async {
        final renew = silentRenew;
        if (!current() ||
            triedSilentRenew ||
            candidateUid == null ||
            renew == null) return false;
        triedSilentRenew = true;
        try {
          renewed = await renew(candidateUid) && current();
        } catch (error) {
          transientRenewal = error is TimeoutException ||
              error is IOException ||
              (error is FeedException &&
                  (error.effectiveKind == FeedErrorKind.network ||
                      error.effectiveKind == FeedErrorKind.timeout));
        }
        if (current() &&
            !renewed &&
            (transientRenewal || wasRenewTransient?.call() == true)) {
          transientRenewal = true;
          throw const FeedException(Copy.unableToConnectToWeiboCheckYour,
              kind: FeedErrorKind.network);
        }
        return renewed;
      }

      void signedOut() {
        uid = null;
        name = null;
        profile = null;
        status = wasKnown ||
                candidateUid != null ||
                (matchesSavedAccount?.call() ?? false)
            ? AccountStatus.expired
            : AccountStatus.guest;
      }

      if ((!ready || session.loginFingerprint == null) &&
          !session.restoreFailed &&
          await tryRenew()) {
        ready = await session.restore();
      }
      if (!current()) return;
      if (!ready) {
        if (session.restoreFailed)
          throw const FeedException(Copy.unableToRestoreLogin);
        signedOut();
      } else {
        Future<Map<String, dynamic>> config() async {
          final json = await getJson(Uri.https('m.weibo.cn', '/api/config'));
          requireSuccess(json);
          return asMap(json['data']);
        }

        bool loggedOut(Object? value) =>
            value == false || value == 0 || value == '0';
        Map<String, dynamic> data;
        try {
          data = await config();
        } on FeedException catch (error) {
          if (!error.needsSession || error.rateLimited || !await tryRenew())
            rethrow;
          data = await config();
        }
        if (!current()) return;
        if (loggedOut(data['login']) && await tryRenew()) {
          data = await config();
        }
        if (!current()) return;
        final login = data['login'];
        if (login == true || login == 1 || login == '1') {
          final id = '${data['uid'] ?? ''}';
          if (!isPositiveNumericId(id))
            throw const FeedException(Copy.loginIdentityNotVerified);
          if ((expectedUid != null && expectedUid != id) ||
              (renewed && id != candidateUid)) {
            throw const FeedException(
                Copy.theWebSessionsBelongToDifferentAccounts);
          }
          if (uid != id) {
            name = null;
            profile = null;
          }
          uid = id;
          _verifiedGeneration = generation;
          status = AccountStatus.authenticated;
          if (name == null && (fetchName != null || fetchProfile != null)) {
            unawaited(() async {
              try {
                final loaded = await fetchProfile?.call(id);
                if (loaded != null && loaded.uid != id) return;
                final value =
                    (loaded?.name ?? await fetchName?.call(id) ?? '').trim();
                if (current() &&
                    uid == id &&
                    (loaded != null || value.isNotEmpty)) {
                  profile = loaded;
                  if (value.isNotEmpty) name = value;
                  notifyListeners();
                }
              } catch (_) {
                /* Missing profile data does not invalidate login. */
              }
            }());
          }
        } else if (loggedOut(login)) {
          signedOut();
        } else {
          throw const FeedException(Copy.unexpectedLoginResponseFormat);
        }
      }
    } catch (_) {
      if (current() && (transientRenewal || status != AccountStatus.expired)) {
        status = AccountStatus.unavailable;
      }
    } finally {
      if (current()) {
        _lastCheck = transientRenewal ? null : _now();
        span?.finish(switch (status) {
          AccountStatus.authenticated => DiagnosticOutcome.authenticated,
          AccountStatus.guest => DiagnosticOutcome.guest,
          AccountStatus.expired => DiagnosticOutcome.expired,
          _ => DiagnosticOutcome.unavailable,
        });
        notifyListeners();
      } else {
        span?.finish(DiagnosticOutcome.cancelled);
      }
    }
  }

  Future<void> refreshProfile() async {
    final id = verifiedUid;
    final generation = session.generation;
    if (!isLoggedIn || id == null) return;
    try {
      final loaded = await fetchProfile?.call(id);
      if (_disposed ||
          !isLoggedIn ||
          session.generation != generation ||
          uid != id ||
          loaded?.uid != id) return;
      profile = loaded;
      if (loaded!.name.trim().isNotEmpty) name = loaded.name.trim();
      notifyListeners();
    } catch (_) {
      // Keep the last verified profile until it can be refreshed.
    }
  }

  void invalidate() {
    _request++;
    _pending = null;
    _lastCheck = null;
    _lastRejectionCheck = null;
    uid = null;
    name = null;
    profile = null;
    _verifiedGeneration = null;
    status = AccountStatus.guest;
    notifyListeners();
  }

  @override
  void dispose() {
    session.removeListener(_onSessionChanged);
    _disposed = true;
    _request++;
    super.dispose();
  }
}
