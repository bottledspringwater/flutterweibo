// Read-only official-page observation with the app's existing cookies.
// Run with --no-uninstall; no sign-in, logout or interaction writes.
import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'package:flutterweibo/session/weibo_transport.dart';
import 'package:flutterweibo/feed/feed_data.dart';

const observeComments = r'''
(() => {
  const rows = window.__commentPageProbe = [];
  const allowed = new Set(['/message/cmt','/message/myCmt','/ajax/message/cmt','/ajax/message/myCmt','/api/config','/ajax/statuses/config']);
  const record = (url, status, json) => {
    const u = new URL(url, location.href);
    if (!allowed.has(u.pathname)) return;
    const list = Array.isArray(json.data) ? json.data : json.data?.comments ?? json.data?.data;
    rows.push({path:u.pathname,query:[...u.searchParams.keys()],safeQuery:Object.fromEntries([...u.searchParams].filter(([k])=>['page','filter','filter_by_author','type'].includes(k))),http:status,ok:json.ok,
      dataFalse:json.data === false,count:Array.isArray(list)?list.length:null,
      login:typeof json.data?.login==='boolean'?json.data.login:null});
  };
  const open = XMLHttpRequest.prototype.open;
  XMLHttpRequest.prototype.open = function(method,url,...args) {
    if(method==='GET' && allowed.has(new URL(url,location.href).pathname)) {
      this.addEventListener('load',()=>{try{record(url,this.status,this.responseType==='json'?this.response:JSON.parse(this.responseText));}catch(e){}});
    }
    return open.call(this,method,url,...args);
  };
  const fetch = window.fetch;
  window.fetch = function(input,...args) {
    const url = typeof input==='string'?input:input.url;
    const result = fetch.call(this,input,...args);
    if(allowed.has(new URL(url,location.href).pathname))result.then(r=>r.clone().json().then(j=>record(url,r.status,j)).catch(()=>{}));
    return result;
  };
})();
''';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('official comment pages use the app account', (tester) async {
    PlatformInAppWebViewController.debugLoggingSettings.enabled = false;
    await tester.runAsync(() async {
      for (final site in WeiboSite.values) {
        final session = WebSession(site: site);
        await session.restore();
        final transport = WeiboTransport(session);
        if (site == WeiboSite.desktop) {
          final before = await transport
              .getJson(Uri.https(site.host, '/ajax/message/cmt'));
          final items = asMap(before['data'])['comments'];
          debugPrint(
              'COMMENT_PAGE before count=${items is List ? items.length : 'unknown'}');
        }
        final loaded = Completer<void>();
        final web = HeadlessInAppWebView(
            initialUrlRequest: URLRequest(
                url: WebUri(
                    '${site.origin}${site == WeiboSite.mobile ? 'message/cmt' : 'comment/inbox'}')),
            initialSettings:
                InAppWebViewSettings(userAgent: session.snapshot.userAgent),
            initialUserScripts: UnmodifiableListView([
              UserScript(
                  source: observeComments,
                  injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START)
            ]),
            onLoadStop: (controller, url) {
              if (url?.host == site.host && !loaded.isCompleted)
                loaded.complete();
            });
        try {
          await web.run();
          await loaded.future.timeout(const Duration(seconds: 35));
          Object? observations;
          for (var i = 0; i < 20; i++) {
            observations = await web.webViewController!
                .evaluateJavascript(source: 'window.__commentPageProbe || []');
            if (observations is List &&
                observations.any(
                    (r) => r is Map && '${r['path']}'.endsWith('/cmt'))) break;
            await Future<void>.delayed(const Duration(seconds: 1));
          }
          final page = await web.webViewController!
              .callAsyncJavaScript(functionBody: r'''
            return {host:location.hostname,path:location.pathname,
              emptyCommentHint:/暂无评论|还没有评论|暂无消息|还没有收到|没有收到/.test(document.body.innerText),
              loginForm:!!document.querySelector('input[type=password]'),
              commentNavigation:/收到的评论|评论我的|发出的评论/.test(document.body.innerText)};
          ''');
          debugPrint(
              'COMMENT_PAGE site=${site.name} observed=$observations page=${page?.value} scriptError=${page?.error != null}');
          if (site == WeiboSite.desktop) {
            final after = await transport
                .getJson(Uri.https(site.host, '/ajax/message/cmt'));
            final items = asMap(after['data'])['comments'];
            debugPrint(
                'COMMENT_PAGE after count=${items is List ? items.length : 'unknown'}');
            final client = HttpClient();
            try {
              final snapshot = session.snapshot;
              final request = await client
                  .getUrl(Uri.https(site.host, '/ajax/message/cmt'));
              request.headers.set('Cookie', snapshot.cookieHeader);
              request.headers.set('User-Agent', snapshot.userAgent);
              request.headers.set('Accept', 'application/json');
              request.headers.set('Referer', 'https://weibo.com/comment/inbox');
              request.headers.set('X-Requested-With', 'XMLHttpRequest');
              if (snapshot.xsrfToken != null)
                request.headers.set('X-XSRF-TOKEN', snapshot.xsrfToken!);
              final response = await request.close();
              final json =
                  jsonDecode(await response.transform(utf8.decoder).join())
                      as Map<String, dynamic>;
              final rows = asMap(json['data'])['comments'];
              debugPrint(
                  'COMMENT_PAGE referer count=${rows is List ? rows.length : 'unknown'} http=${response.statusCode}');
            } finally {
              client.close(force: true);
            }
            for (final label in ['关注人的评论', '发出的评论']) {
              final clicked = await web.webViewController!
                  .callAsyncJavaScript(functionBody: '''
                  const node = [...document.querySelectorAll('*')].find(e=>e.childElementCount===0 && e.textContent.trim()===label);
                  if (!node) return false;
                  node.click(); return true;
                ''', arguments: {'label': label});
              if (clicked?.value == true)
                await Future<void>.delayed(const Duration(seconds: 2));
              final observed = await web.webViewController!.evaluateJavascript(
                  source: 'window.__commentPageProbe || []');
              debugPrint(
                  'COMMENT_PAGE selected=$label clicked=${clicked?.value} observed=$observed');
            }
          }
        } finally {
          await web.dispose();
          transport.close();
          session.dispose();
        }
      }
    });
  }, timeout: const Timeout(Duration(minutes: 3)));
}
