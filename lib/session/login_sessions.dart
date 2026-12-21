import 'package:flutter_inappwebview/flutter_inappwebview.dart' show Cookie;

import 'web_session.dart';

/// A new login replaces the complete previous login, across both website jars.
/// Ordinary cold-start restoration never uses this coordinator.
class LoginSessions {
  LoginSessions(this.sessions);
  final List<WebSession> sessions;
  Future<void>? _pending;
  Future<void>? _activateTail;

  Future<void> replace(Future<void> Function() showLogin,
      {Future<void>? beforeClear}) {
    return _pending ??= _track(_replace(showLogin, beforeClear));
  }

  Future<void> _track(Future<void> operation) {
    late final Future<void> current;
    current = operation.whenComplete(() {
      if (identical(_pending, current)) _pending = null;
    });
    return current;
  }

  Future<void> _runActivate(
      List<List<Cookie>> snapshot, Future<void>? beforeClear) {
    final current = _pending = _track(_replace(() async {
      try {
        await Future.wait([
          for (var i = 0; i < sessions.length; i++)
            sessions[i].installCookies(snapshot[i]),
        ]);
      } catch (_) {
        // No partially installed account may be read after leaving the flow.
        await Future.wait(sessions.map((session) => session.clear()));
        rethrow;
      }
    }, beforeClear));
    return current;
  }

  /// Installs complete jars as a new login. Starts synchronously when idle and
  /// serializes overlapping activations so a failed prior login never blocks recovery.
  Future<void> activate(List<List<Cookie>> jars, {Future<void>? beforeClear}) {
    if (jars.length != sessions.length) {
      throw ArgumentError('One cookie jar is required per session');
    }
    final snapshot = [for (final jar in jars) List<Cookie>.of(jar)];
    final waitFor = _activateTail ?? _pending;
    final Future<void> run = waitFor == null
        ? _runActivate(snapshot, beforeClear)
        : waitFor.catchError((Object _) {}).then((_) async {
            while (_pending != null) {
              try {
                await _pending;
              } catch (_) {}
            }
            await _runActivate(snapshot, beforeClear);
          });
    late final Future<void> tracked;
    tracked = run.whenComplete(() {
      if (identical(_activateTail, tracked)) _activateTail = null;
    });
    _activateTail = tracked;
    return tracked;
  }

  Future<void> _replace(
      Future<void> Function() showLogin, Future<void>? beforeClear) async {
    try {
      // Start every generation change before awaiting any native operation.
      // All old responses become stale and all backups are deleted before the
      // first webpage can create new login cookies in the shared native store.
      await Future.wait(sessions.map((s) =>
          s.beginWebFlow(clearExisting: true, beforeClear: beforeClear)));
      await showLogin();
    } finally {
      for (final session in sessions) {
        session.endWebFlow();
      }
    }
  }
}
