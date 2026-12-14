import 'package:flutterweibo/messages/messages_controller.dart';
// Read-only investigation. Preserve the installed session with --no-uninstall.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'package:flutterweibo/session/weibo_transport.dart';
import 'package:flutterweibo/messages/messages_api.dart';

void record(String stage, Map<String, Object?> facts) =>
    debugPrint('COMMENT_CONTEXT ${jsonEncode({'stage': stage, ...facts})}');

Future<void> inspect(WebSession session, String stage,
    {Map<String, String> headers = const {}}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final snapshot = session.snapshot;
    final desktop = session.site == WeiboSite.desktop;
    final request = await client.getUrl(Uri.https(
        session.site.host,
        desktop ? '/ajax/message/cmt' : '/message/cmt',
        desktop ? null : {'page': '1'}));
    request.followRedirects = false;
    request.headers.set('Cookie', snapshot.cookieHeader);
    request.headers.set('User-Agent', snapshot.userAgent);
    request.headers.set('Accept', 'application/json');
    request.headers.set('Referer', session.site.origin);
    request.headers.set('X-Requested-With', 'XMLHttpRequest');
    if (snapshot.xsrfToken != null)
      request.headers.set('X-XSRF-TOKEN', snapshot.xsrfToken!);
    headers.forEach(request.headers.set);
    final response = await request.close().timeout(const Duration(seconds: 20));
    final body = await response
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 20));
    Object? json;
    try {
      json = jsonDecode(body);
    } catch (_) {}
    final data = json is Map ? json['data'] : null;
    final rows = data is List
        ? data
        : data is Map
            ? data[desktop ? 'comments' : 'data']
            : null;
    record(stage, {
      'site': session.site.name,
      'http': response.statusCode,
      'ok': json is Map && json['ok'] is num ? json['ok'] : null,
      'dataFalse': data == false,
      'rows': rows is List ? rows.length : null,
      'cookieCount': session.cookieCount
    });
  } catch (_) {
    record(stage, {'site': session.site.name, 'requestFailed': true});
  } finally {
    client.close(force: true);
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
      'cold restoration, request headers, website initialization and paired comments',
      (tester) async {
    PlatformInAppWebViewController.debugLoggingSettings.enabled = false;
    await tester.runAsync(() async {
      final mobile = WebSession();
      final desktop = WebSession(site: WeiboSite.desktop);
      final mt = WeiboTransport(mobile), dt = WeiboTransport(desktop);
      try {
        for (final session in [mobile, desktop]) {
          final nativeOnly = WebSession(
              store: NativeSessionCookieStore(site: session.site),
              site: session.site);
          try {
            await nativeOnly.restore();
            await inspect(nativeOnly, 'native-only-before-backup');
          } finally {
            nativeOnly.dispose();
          }
          await session.restore();
          await inspect(session, 'backup-restored-before-webpage');
          await inspect(session, 'page-referer-only', headers: {
            'Referer':
                '${session.site.origin}${session.site == WeiboSite.mobile ? 'message' : 'comment/inbox'}'
          });
          if (session.site == WeiboSite.mobile)
            await inspect(session, 'pwa-header-only',
                headers: {'MWeibo-Pwa': '1'});
          await inspect(session, 'accept-header-only',
              headers: {'Accept': 'application/json, text/plain, */*'});
        }
        final identity =
            await mt.getJson(Uri.https('m.weibo.cn', '/api/config'));
        final data = identity['data'];
        final uid = data is Map ? '${data['uid'] ?? ''}' : '';
        final other = await dt.getJson(
            Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'}));
        final same =
            RegExp(r'^[1-9]\d*$').hasMatch(uid) && '${other['data']}' == uid;
        record('identity', {'sameAccount': same});
        expect(same, true);
        final api = MessagesApi(
            getJson: mt.getJson,
            getDesktopJson: dt.getJson,
            expectedUid: () => uid);
        for (final category in CommentCategory.values) {
          var cursor = null as String?;
          final seen = <String>{};
          for (var page = 1; page <= 2; page++) {
            final result = await api.fetch(MessageKind.comments, page,
                cursor: cursor, commentCategory: category);
            record('parsed', {
              'category': category.name,
              'page': page,
              'rows': result.items.length,
              'newRows': result.items.where((item) => seen.add(item.id)).length,
              'withReply':
                  result.items.where((item) => item.reply.isNotEmpty).length,
              'withReplyId':
                  result.items.where((item) => item.replyId != null).length,
              'withImages':
                  result.items.where((item) => item.images.isNotEmpty).length,
              'hasMore': result.hasMore,
              'cursorAdvanced': result.nextCursor != cursor
            });
            if (!result.hasMore) break;
            cursor = result.nextCursor;
          }
        }
        final controller = MessagesController(
            load: (page, cursor) =>
                api.fetch(MessageKind.comments, page, cursor: cursor));
        try {
          await controller.open();
          final previous = {
            for (final entry in controller.items) entry.id: entry
          };
          await controller.more();
          final lostReplies = controller.items.where((entry) {
            final old = previous[entry.id];
            return old != null &&
                old.text == entry.text &&
                old.reply.isNotEmpty &&
                entry.reply.isEmpty;
          }).length;
          record('controller-overlap', {
            'rows': controller.items.length,
            'lostReplyContext': lostReplies,
            'withImages': controller.items
                .where((entry) => entry.images.isNotEmpty)
                .length,
            'error': controller.error != null
          });
          expect(controller.error, isNull);
          expect(lostReplies, 0);
        } finally {
          controller.dispose();
        }

        // Observe ordinary website initialization once, then synchronize its
        // cookies through the production restore path, without any login flow.
        for (final session in [mobile, desktop]) {
          final ready = Completer<void>();
          final web = HeadlessInAppWebView(
              initialUrlRequest: URLRequest(
                  url: WebUri(
                      '${session.site.origin}${session.site == WeiboSite.mobile ? 'message' : 'comment/inbox'}')),
              initialSettings:
                  InAppWebViewSettings(userAgent: session.snapshot.userAgent),
              onLoadStop: (_, url) {
                if (url?.host == session.site.host && !ready.isCompleted)
                  ready.complete();
              });
          try {
            await web.run();
            await ready.future.timeout(const Duration(seconds: 25));
            await Future<void>.delayed(const Duration(seconds: 3));
            await session.restore(controller: web.webViewController);
            await inspect(session, 'after-webpage');
          } catch (_) {
            record('after-webpage',
                {'site': session.site.name, 'webpageReady': false});
          } finally {
            await web.dispose();
          }
        }
      } finally {
        mt.close();
        dt.close();
        mobile.dispose();
        desktop.dispose();
      }
    });
  }, timeout: const Timeout(Duration(minutes: 8)));
}
