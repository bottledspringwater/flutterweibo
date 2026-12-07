// Read-only official mention filters, using existing app cookies.
// Always run with --no-uninstall. Logs paths/filter values/counts only.
import 'dart:async';
import 'dart:collection';
import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';

const observeMentions = r'''
(() => {
  const records = window.__mentionProbe = [];
  const allowed = new Set(['/ajax/statuses/mentions','/ajax/comments/mentions']);
  const open = XMLHttpRequest.prototype.open;
  XMLHttpRequest.prototype.open = function(method,url,...args) {
    const u = new URL(url,location.href);
    if(method==='GET' && allowed.has(u.pathname)) this.addEventListener('load',()=>{
      try {
        const json = this.responseType==='json'?this.response:JSON.parse(this.responseText);
        const rows = json.data?.statuses ?? json.data?.comments;
        records.push({path:u.pathname,query:[...u.searchParams.keys()],
          filters:Object.fromEntries([...u.searchParams].filter(([k])=>['filter_by_author','filter_by_type','page'].includes(k))),
          http:this.status,ok:json.ok,count:Array.isArray(rows)?rows.length:null,
          originals:Array.isArray(rows)?rows.filter(r=>!r.retweeted_status).length:null,
          relatedPosts:Array.isArray(rows)?rows.filter(r=>!!r.status).length:null,
          hasCursor:!!json.data?.next_cursor && json.data.next_cursor!=='0'});
      } catch(e) {}
    });
    return open.call(this,method,url,...args);
  };
})();
''';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('observe all five official mention categories', (tester) async {
    PlatformInAppWebViewController.debugLoggingSettings.enabled = false;
    await tester.runAsync(() async {
      final session = WebSession(site: WeiboSite.desktop);
      await session.restore();
      final loaded = Completer<void>();
      final web = HeadlessInAppWebView(
          initialUrlRequest:
              URLRequest(url: WebUri('https://weibo.com/at/weibo')),
          initialSettings:
              InAppWebViewSettings(userAgent: session.snapshot.userAgent),
          initialUserScripts: UnmodifiableListView([
            UserScript(
                source: observeMentions,
                injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START)
          ]),
          onLoadStop: (_, url) {
            if (url?.host == 'weibo.com' && !loaded.isCompleted)
              loaded.complete();
          });
      try {
        await web.run();
        await loaded.future.timeout(const Duration(seconds: 35));
        for (var i = 0; i < 20; i++) {
          final ready = await web.webViewController!.evaluateJavascript(
              source: "document.body.innerText.includes('原创微博')");
          if (ready == true) break;
          await Future<void>.delayed(const Duration(seconds: 1));
        }
        for (final label in ['@我的微博', '关注人的微博', '原创微博', '@我的评论', '关注人的评论']) {
          final clicked = await web.webViewController!
              .callAsyncJavaScript(functionBody: r'''
                const node = [...document.querySelectorAll('*')].find(e=>
                  e.childElementCount===0 && e.textContent.trim()===label);
                if(!node) return false;
                window.__mentionProbe.length=0;
                node.click(); return true;
              ''', arguments: {'label': label});
          expect(clicked?.value, true,
              reason: 'Official category $label must exist');
          await Future<void>.delayed(const Duration(seconds: 3));
          final records = await web.webViewController!
              .evaluateJavascript(source: 'window.__mentionProbe || []');
          debugPrint('MENTION_PAGE label=$label observed=$records');
        }
      } finally {
        await web.dispose();
        session.dispose();
      }
    });
  }, timeout: const Timeout(Duration(minutes: 3)));
}
