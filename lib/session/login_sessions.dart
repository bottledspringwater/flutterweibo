import 'package:flutter_inappwebview/flutter_inappwebview.dart' show Cookie;

import 'web_session.dart';

/// A new login replaces the complete previous login, across both website jars.
/// Ordinary cold-start restoration never uses this coordinator.
class LoginSessions {
  LoginSessions(this.sessions);
  final List<WebSession> sessions;
  Future<void>? _pending;

  Future<void> replace(Future<void> Function() showLogin,
      {Future<void>? beforeClear}) {
    return _pending ??=
        _replace(showLogin, beforeClear).whenComplete(() => _pending = null);
  }

  Future<void> activate(List<List<Cookie>> jars, {Future<void>? beforeClear}) {
    if (jars.length != sessions.length) {
      throw ArgumentError('One cookie jar is required per session');
    }
    return replace(() async {
      try {
        await Future.wait([
          for (var i = 0; i < sessions.length; i++)
            sessions[i].installCookies(jars[i]),
        ]);
      } catch (_) {
        // No partially installed account may be read after leaving the flow.
        await Future.wait(sessions.map((session) => session.clear()));
        rethrow;
      }
    }, beforeClear: beforeClear);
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
