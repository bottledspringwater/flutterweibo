// Temporary read-only diagnostic. Always run with --no-uninstall.
// Reports account fingerprints and counts; never account IDs, cookies or text.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';

String fingerprint(String uid) =>
    uid.isEmpty ? 'none' : sha256.convert(utf8.encode(uid)).toString().substring(0, 12);

Future<Map<String, dynamic>?> read(WebSession session, String path,
    {Map<String, String>? query}) async {
  if (!session.hasCookies) return null;
  final snapshot = session.snapshot;
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final request = await client.getUrl(Uri.https(session.site.host, path, query));
    request.followRedirects = false;
    request.headers.set(HttpHeaders.cookieHeader, snapshot.cookieHeader);
    request.headers.set(HttpHeaders.userAgentHeader, snapshot.userAgent);
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    request.headers.set('Referer', session.site.origin);
    request.headers.set('X-Requested-With', 'XMLHttpRequest');
    if (snapshot.xsrfToken != null) {
      request.headers.set('X-XSRF-TOKEN', snapshot.xsrfToken!);
    }
    final response = await request.close().timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) return {'http': response.statusCode};
    final body = await response.transform(utf8.decoder).join().timeout(const Duration(seconds: 20));
    final parsed = jsonDecode(body);
    return parsed is Map<String, dynamic> ? parsed : null;
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}

String summary(Map<String, dynamic>? json, String key) {
  if (json == null) return 'unavailable';
  final data = json['data'];
  final rows = data is List ? data : data is Map ? data[key] : null;
  final count = rows is List ? rows.length : null;
  final reposts = rows is List && key == 'statuses'
      ? rows.where((row) => row is Map && row['retweeted_status'] is Map &&
          (row['retweeted_status'] as Map).isNotEmpty).length
      : null;
  return 'http=${json['http'] ?? 200} ok=${json['ok']} dataFalse=${data == false} '
      'count=${count ?? 'unknown'}${reposts == null ? '' : ' reposts=$reposts'}';
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('compare mobile and desktop accounts without private output',
      (tester) async {
    await tester.runAsync(() async {
      final mobile = WebSession();
      final desktop = WebSession(site: WeiboSite.desktop);
      try {
        await mobile.restore();
        await desktop.restore();
        final config = await read(mobile, '/api/config');
        final mobileData = config?['data'];
        final mobileLogin = mobileData is Map &&
            (mobileData['login'] == true || mobileData['login'] == 1);
        final mobileUid = mobileLogin ? '${mobileData['uid'] ?? ''}' : '';
        final desktopIdentity = await read(desktop, '/ajax/statuses/config',
            query: {'type': 'uid', 'loginUid': mobileUid});
        final desktopUid = '${desktopIdentity?['data'] ?? ''}';
        final desktopKnown = RegExp(r'^[1-9]\d*$').hasMatch(desktopUid);
        debugPrint('IDENTITY mobileLogin=$mobileLogin mobile=${fingerprint(mobileUid)} '
            'desktopKnown=$desktopKnown desktop=${desktopKnown ? fingerprint(desktopUid) : 'none'} '
            'same=${mobileUid.isNotEmpty && mobileUid == desktopUid}');
        for (final (path, key) in [
          ('/message/cmt', 'data'),
          ('/message/mentionsCmt', 'data'),
          ('/message/mentionsAt', 'data'),
          ('/message/attitude', 'data'),
        ]) {
          final result = await read(mobile, path, query: {'page': '1'});
          debugPrint('MOBILE path=$path ${summary(result, key)}');
        }
        final unread = await read(mobile, '/api/remind/unread');
        final unreadData = unread?['data'];
        final unreadParts = <String, Object?>{};
        if (unreadData is Map) {
          for (final key in [
            'cmt', 'comment', 'comments', 'at', 'atme', 'mention',
            'mentions', 'attitude', 'like', 'likes', 'repost', 'reposts'
          ]) {
            final value = unreadData[key];
            if (value is num || value is bool) unreadParts[key] = value;
          }
        }
        debugPrint('UNREAD ok=${unread?['ok']} counters=$unreadParts');
        for (final (path, key) in [
          ('/ajax/message/cmt', 'comments'),
          ('/ajax/comments/mentions', 'comments'),
          ('/ajax/statuses/mentions', 'statuses'),
          ('/ajax/message/attitudes', 'attitudes'),
        ]) {
          final result = await read(desktop, path);
          debugPrint('DESKTOP path=$path ${summary(result, key)}');
        }
        final recent = await read(desktop, '/ajax/message/msgList',
            query: {'type': 'all'});
        debugPrint('DESKTOP_RECENT ${summary(recent, 'list')}');
      } finally {
        mobile.dispose();
        desktop.dispose();
      }
    });
  }, timeout: const Timeout(Duration(minutes: 3)));
}
