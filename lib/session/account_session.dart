import '../l10n/copy.dart';
import 'dart:async';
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
    final wasKnown = status == AccountStatus.expired || uid != null;
    final span = diagnostics?.begin(DiagnosticEvent.sessionCheck,
        target: reason ?? DiagnosticTarget.manualCheck,
        source: DiagnosticSource.mobile);
    if (!isLoggedIn && status != AccountStatus.expired) {
      status = AccountStatus.restoring;
      notifyListeners();
    }
    try {
      final ready = await session.restore();
      if (!current()) return;
      // Let the UI restore its local landing before waiting for the network.
      await onLocalRestored?.call();
      if (!current()) return;
      if (!ready) {
        if (session.restoreFailed)
          throw const FeedException(Copy.unableToRestoreLogin);
        uid = null;
        name = null;
        profile = null;
        status = wasKnown ? AccountStatus.expired : AccountStatus.guest;
      } else {
        final json = await getJson(Uri.https('m.weibo.cn', '/api/config'));
        if (!current()) return;
        requireSuccess(json);
        final data = asMap(json['data']);
        final login = data['login'];
        if (login == true || login == 1 || login == '1') {
          final id = '${data['uid'] ?? ''}';
          if (!RegExp(r'^[1-9]\d*$').hasMatch(id))
            throw const FeedException(Copy.loginIdentityNotVerified);
          if (expectedUid != null && expectedUid != id) {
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
        } else if (login == false || login == 0 || login == '0') {
          uid = null;
          name = null;
          profile = null;
          status = wasKnown || (matchesSavedAccount?.call() ?? false)
              ? AccountStatus.expired
              : AccountStatus.guest;
        } else {
          throw const FeedException(Copy.unexpectedLoginResponseFormat);
        }
      }
    } catch (_) {
      if (current() && status != AccountStatus.expired) {
        status = AccountStatus.unavailable;
      }
    } finally {
      if (current()) {
        _lastCheck = _now();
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
