import 'dart:convert';
import 'dart:io' as io;
import 'package:crypto/crypto.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import '../../feed/feed_data.dart';
import '../../l10n/copy.dart';
import '../../session/cookie_backup.dart';
import '../../session/web_session.dart';
import '../../session/weibo_site.dart';
import '../../session/weibo_transport.dart';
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
  static String? _fingerprint(List<Cookie> cookies) {
    final value = cookies.where((c) => c.name == 'SUB').firstOrNull?.value;
    return value == null
        ? null
        : sha256.convert(utf8.encode('$value')).toString();
  }

  Future<UnreadCounts> read(NotificationIdentity identity) async {
    if (_closed) throw StateError('Notification reader closed');
    final cookies = await backup.read();
    final session =
        WebSession(store: _FrozenCookies(cookies, identity.userAgent));
    try {
      await session.restore();
      if (_closed || session.loginFingerprint != identity.fingerprint)
        throw const FeedException(Copy.yourAccountHasChanged,
            needsSession: true);
      final snapshot = session.snapshot;
      _transport = WeiboTransport(session);
      final result = await UnreadCounts.fetch((uri) {
        if (uri.host != 'm.weibo.cn' || uri.path != '/api/remind/unread')
          throw const FormatException('Unsupported notification endpoint');
        return request?.call(uri, snapshot) ??
            _transport!.getJson(uri, restoreSession: false);
      }, identity.uid);
      final saved = await backup.read();
      if (_closed || _fingerprint(saved) != identity.fingerprint)
        throw const FeedException(Copy.yourAccountHasChanged,
            needsSession: true);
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
