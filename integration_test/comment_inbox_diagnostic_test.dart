// Read-only native transport probe. Preserve the app with --no-uninstall.
// Logs structural facts only, never cookie values, names or message content.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/session/account_session.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'package:flutterweibo/session/weibo_transport.dart';
import 'inbox_identity_diagnostic_test.dart' as diagnostic;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('observe native comment inbox without altering login',
      (tester) async {
    PlatformInAppWebViewController.debugLoggingSettings.enabled = false;
    await tester.runAsync(() async {
      final mobile = WebSession();
      final desktop = WebSession(site: WeiboSite.desktop);
      final mt = WeiboTransport(mobile);
      final dt = WeiboTransport(desktop);
      final account = AccountSession(session: mobile, getJson: mt.getJson);
      try {
        await account.restore();
        debugPrint('COMMENT_PROBE account=${account.status.name}');
        Future<Map<String, dynamic>> capture(Uri uri) async {
          final transport = uri.host == 'm.weibo.cn' ? mt : dt;
          try {
            final json = await transport.getJson(uri);
            if (uri.path.endsWith('/config')) {
              debugPrint(
                  'COMMENT_PROBE identity ok=${json['ok']} matches=${'${json['data']}' == account.uid}');
              return json;
            }
            final data = json['data'];
            final rows = data is List
                ? data
                : asMap(data)[uri.host == 'm.weibo.cn' ? 'data' : 'comments'];
            var withUser = 0, withName = 0, withId = 0, withPost = 0;
            if (rows is List) {
              for (final raw in rows) {
                final row = asMap(raw);
                final user = asMap(row['user']);
                if (user.isNotEmpty) withUser++;
                if (user['screen_name'] is String) withName++;
                if ('${row['idstr'] ?? row['id'] ?? row['mid'] ?? ''}'
                    .isNotEmpty) withId++;
                if (asMap(row['status']).isNotEmpty) withPost++;
              }
            }
            debugPrint(
                'COMMENT_PROBE host=${uri.host} http=${transport.lastStatusCode} ok=${json['ok']} '
                '${messageResponseShape(json)} user=$withUser name=$withName id=$withId post=$withPost');
            return json;
          } catch (error) {
            debugPrint(
                'COMMENT_PROBE host=${uri.host} http=${transport.lastStatusCode} error=${error is FeedException ? error.message : error.runtimeType}');
            rethrow;
          }
        }

        final api = MessagesApi(
            getJson: capture,
            getDesktopJson: capture,
            expectedUid: () => account.uid);
        try {
          final page = await api.fetch(MessageKind.comments, 1);
          debugPrint(
              'COMMENT_PROBE parsed=${page.items.length} source=${page.source} more=${page.hasMore}');
        } catch (error) {
          debugPrint(
              'COMMENT_PROBE parseError=${error is FeedException ? error.message : error.runtimeType}');
          rethrow;
        }
        final identity = await dt.getJson(
            Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'}));
        debugPrint(
            'COMMENT_PROBE unpromptedIdentity known=${RegExp(r'^[1-9]\d*$').hasMatch('${identity['data']}')} matches=${'${identity['data']}' == account.uid}');
        for (final pwa in [false, true]) {
          final snapshot = mobile.snapshot;
          final client = HttpClient();
          try {
            final request = await client
                .getUrl(Uri.https('m.weibo.cn', '/message/cmt', {'page': '1'}));
            request.followRedirects = false;
            request.headers.set('Cookie', snapshot.cookieHeader);
            request.headers.set('User-Agent', snapshot.userAgent);
            request.headers.set('Accept', 'application/json, text/plain, */*');
            request.headers.set('Referer', 'https://m.weibo.cn/message');
            request.headers.set('X-Requested-With', 'XMLHttpRequest');
            if (pwa) request.headers.set('MWeibo-Pwa', '1');
            if (snapshot.xsrfToken != null)
              request.headers.set('X-XSRF-TOKEN', snapshot.xsrfToken!);
            final response =
                await request.close().timeout(const Duration(seconds: 20));
            final json =
                jsonDecode(await response.transform(utf8.decoder).join())
                    as Map<String, dynamic>;
            debugPrint(
                'COMMENT_PROBE headers pwa=$pwa http=${response.statusCode} ok=${json['ok']} ${messageResponseShape(json)}');
          } finally {
            client.close(force: true);
          }
        }
        final ready = Completer<void>();
        final web = HeadlessInAppWebView(
          initialUrlRequest:
              URLRequest(url: WebUri('https://m.weibo.cn/message')),
          onLoadStop: (controller, url) {
            if (url?.host == 'm.weibo.cn' && !ready.isCompleted)
              ready.complete();
          },
        );
        try {
          await web.run();
          await ready.future.timeout(const Duration(seconds: 30));
          final result =
              await web.webViewController!.callAsyncJavaScript(functionBody: '''
            const results = [];
            for (const pwa of [false, true]) {
              const headers = {'Accept':'application/json, text/plain, */*','X-Requested-With':'XMLHttpRequest'};
              if (pwa) headers['MWeibo-Pwa'] = '1';
              const response = await fetch('/message/cmt?page=1', {credentials:'include', headers});
              const json = await response.json();
              const rows = Array.isArray(json.data) ? json.data : json.data?.data;
              results.push({pwa, http:response.status, ok:json.ok, dataFalse:json.data === false,
                count:Array.isArray(rows)?rows.length:null,
                withName:Array.isArray(rows)?rows.filter(r=>typeof r.user?.screen_name==='string').length:null});
            }
            return results;
          ''');
          debugPrint(
              'COMMENT_PROBE webview error=${result?.error != null} results=${result?.value}');
          await mobile.restore(controller: web.webViewController);
          final after = await mt
              .getJson(Uri.https('m.weibo.cn', '/message/cmt', {'page': '1'}));
          debugPrint(
              'COMMENT_PROBE afterWebview ok=${after['ok']} ${messageResponseShape(after)}');
          final mentioned = await diagnostic
              .read(mobile, '/message/mentionsCmt', query: {'page': '1'});
          debugPrint(
              'COMMENT_PROBE mobileMentioned ${diagnostic.summary(mentioned, 'data')}');
          final desktopMentioned =
              await diagnostic.read(desktop, '/ajax/comments/mentions');
          debugPrint(
              'COMMENT_PROBE desktopMentioned ${diagnostic.summary(desktopMentioned, 'comments')}');
        } finally {
          await web.dispose();
        }
      } finally {
        account.dispose();
        mt.close();
        dt.close();
        mobile.dispose();
        desktop.dispose();
      }
    });
  }, timeout: const Timeout(Duration(minutes: 3)));
}
