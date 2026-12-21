import 'dart:convert';
import 'dart:io' as io;
import 'package:crypto/crypto.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import '../../feed/feed_data.dart';
import '../../l10n/copy.dart';
import '../../session/cookie_backup.dart';
import '../../session/web_session.dart';
import '../../session/request_scheduler.dart';
import '../../session/weibo_site.dart';
import '../../session/weibo_transport.dart';
import '../chat_api.dart';
import '../unread_counts.dart';
import 'notification_types.dart';

/// This store has no native WebView methods and never mutates the secure backup.
class _FrozenCookies extends SessionCookieStore {
  _FrozenCookies(this.cookies, this.agent);
  final List<Cookie> cookies;
  final String agent;
  @override
  Future<List<Cookie>> read(InAppWebViewController? controller) async =>
      cookies;
  @override
  Future<String> userAgent() async => agent;
  @override
  Future<void> write(io.Cookie cookie) async {}
  @override
  Future<bool> clear() async => false;
}

class NotificationUnreadReader {
  NotificationUnreadReader({CookieBackup? backup, this.request})
      : backup = backup ?? SecureCookieBackup(WeiboSite.mobile);
  final CookieBackup backup;
  final Future<Map<String, dynamic>> Function(Uri, SessionSnapshot)? request;
  WeiboTransport? _transport;
  bool _closed = false;

  /// The saved cookies now belong to another account (or the reader was
  /// closed mid-read). This is not a server-side session expiry: the
  /// background runner reports it as `sessionChanged` and leaves the newly
  /// active account's periodic job alone
  /// (see `NotificationBackgroundRunner.isAccountChange`).
  static const accountChanged =
      FeedException(Copy.yourAccountHasChanged, needsSession: true);
  static String? _fingerprint(List<Cookie> cookies) {
    final value = cookies.where((c) => c.name == 'SUB').firstOrNull?.value;
    return value == null
        ? null
        : sha256.convert(utf8.encode('$value')).toString();
  }

  Future<UnreadCounts> read(
    NotificationIdentity identity, {
    Set<NotificationKind>? enabledKinds,
  }) async {
    if (_closed) throw StateError('Notification reader closed');
    final cookies = await backup.read();
    final session = WebSession(
        requestScope: RequestScope.persistent(() => identity.fingerprint,
            scopePrefix: 'mobile')
          ..verified(identity.uid),
        store: _FrozenCookies(cookies, identity.userAgent));
    try {
      await session.restore();
      if (_closed || session.loginFingerprint != identity.fingerprint)
        throw accountChanged;
      final snapshot = session.snapshot;
      _transport = WeiboTransport(session);
      Future<Map<String, dynamic>> fetchJson(Uri uri) =>
          request?.call(uri, snapshot) ??
          _transport!.getJson(uri, restoreSession: false, background: true);
      var result = await UnreadCounts.fetch((uri) {
        if (uri.host != 'm.weibo.cn' || uri.path != '/api/remind/unread')
          throw const FormatException('Unsupported notification endpoint');
        return fetchJson(uri);
      }, identity.uid);
      if (!_closed &&
          result.groups == null &&
          enabledKinds?.contains(NotificationKind.groups) == true) {
        try {
          final msglistJson = await fetchJson(
              Uri.https('m.weibo.cn', '/message/msglist', {'page': '1'}));
          final groupTotal = ChatApi.parseGroupUnreadTotal(msglistJson);
          if (groupTotal != null) {
            result = result.withGroups(groupTotal);
          }
        } catch (error) {
          if (stopsFetch(error)) rethrow;
          // Best effort: preserve primary unread counts if msglist fails.
        }
      }
      final saved = await backup.read();
      if (_closed || _fingerprint(saved) != identity.fingerprint)
        throw accountChanged;
      return result;
    } finally {
      _transport?.close();
      _transport = null;
      session.dispose();
    }
  }

  void close() {
    _closed = true;
    _transport?.close();
  }
}
