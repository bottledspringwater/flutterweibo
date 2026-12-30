import 'dart:async';
import 'dart:io' as io;

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/diagnostics/diagnostic_log.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/session/account_session.dart';
import 'package:flutterweibo/session/request_scheduler.dart';
import 'package:flutterweibo/session/saved_accounts_store.dart';
import 'package:flutterweibo/session/sso_session_renewer.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';

import 'cookie_persistence_test.dart' show MemoryBackup, RestorableStore;

class _Port implements CookiePort {
  final jars = <String, List<Cookie>>{};
  final writes = <String>[];
  @override
  Future<List<Cookie>> getAll(String origin) async => jars[origin] ?? [];
  @override
  Future<void> setCookie(String origin, Cookie cookie) async {
    writes.add(origin);
    (jars[origin] ??= []).add(cookie);
  }
}

class _ReadFailingStore extends RestorableStore {
  bool failReads = false;
  @override
  Future<List<Cookie>> read(InAppWebViewController? controller) async {
    if (failReads) throw StateError('native read failed');
    return super.read(controller);
  }
}

class _Storage implements SavedAccountsStorage {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String input) async {
    value = input;
  }
}

class _View extends Fake implements HeadlessInAppWebView {
  _View(this.webViewController);
  @override
  final _Controller webViewController;
  bool closed = false;
  @override
  Future<void> run() async {}
  @override
  Future<void> dispose() async {
    closed = true;
  }
}

class _Controller extends Fake implements InAppWebViewController {
  _Controller(this.store, this.uid, {this.desktop = false});
  final bool desktop;
  Object? loginResult;
  final checks = <Map<String, dynamic>>[];
  final RestorableStore store;
  final String uid;
  final urls = <String>[];
  @override
  Future<void> loadUrl(
      {required URLRequest urlRequest,
      Uri? iosAllowingReadAccessTo,
      WebUri? allowingReadAccessTo}) async {
    urls.add(urlRequest.url.toString());
    store.cookies = [Cookie(name: 'SUB', value: uid)];
  }

  @override
  Future<WebUri?> getUrl() async => WebUri(!desktop
      ? 'https://m.weibo.cn/'
      : urls.length == 1
          ? 'https://weibo.com/newlogin?entry=miniblog'
          : 'https://weibo.com/');
  @override
  Future<CallAsyncJavaScriptResult?> callAsyncJavaScript(
      {required String functionBody,
      Map<String, dynamic> arguments = const {},
      ContentWorld? contentWorld}) async {
    checks.add(arguments);
    return CallAsyncJavaScriptResult(
        value: loginResult ?? (arguments['expectedUid'] == uid));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late RestorableStore store, desktopStore;
  late WebSession mobile, desktop;
  late _Port port;
  late SsoCookieVault vault;
  late DateTime now;
  setUp(() {
    store = RestorableStore();
    mobile = WebSession(store: store);
    desktopStore = RestorableStore()..cookies = [];
    desktop = WebSession(store: desktopStore, site: WeiboSite.desktop);
    port = _Port();
    vault = SsoCookieVault(backup: MemoryBackup(), port: port);
    now = DateTime.utc(2026);
  });
  tearDown(() {
    mobile.dispose();
    desktop.dispose();
  });
  SilentSsoRenewer renewer(
      {Future<bool> Function(WeiboSite, String)? attempt,
      HeadlessInAppWebView Function()? create}) {
    final r = SilentSsoRenewer(
        mobileSession: mobile,
        desktopSession: desktop,
        ssoVault: vault,
        runAttempt: attempt,
        now: () => now,
        allowInTests: true,
        createWebView: create);
    addTearDown(r.dispose);
    return r;
  }

  Map<String, dynamic> config(bool login, {String uid = '123'}) => {
        'ok': 1,
        'data': {'login': login, 'uid': uid}
      };
  test('only root authentication cookies are promoted', () {
    final store = NativeSessionCookieStore(site: WeiboSite.desktop);
    expect(store.effectiveCookieDomain('SUB', null), '.weibo.com');
    expect(store.effectiveCookieDomain('ALF', 'Weibo.COM'), '.weibo.com');
    expect(
        store.effectiveCookieDomain('SUB', 'api.weibo.com'), 'api.weibo.com');
    expect(store.effectiveCookieDomain('other', null), isNull);
    expect(NativeSessionCookieStore().effectiveCookieDomain('SUBP', null),
        '.weibo.cn');
  });

  test('Android cookies retain inferred SSO domain and value', () async {
    port.jars['https://passport.weibo.com/'] = [
      Cookie(name: 'SUB', value: 'token'),
      Cookie(name: 'other', value: 'local')
    ];
    port.jars['https://passport.weibo.cn/'] = [
      Cookie(name: 'SUB', value: 'cn')
    ];
    port.jars['https://login.sina.com.cn/'] = [
      Cookie(name: 'LT', value: 'ticket')
    ];
    expect({
      for (final c in await vault.captureFromNative()) c.value: c.domain
    }, {
      'token': '.weibo.com',
      'local': 'passport.weibo.com',
      'cn': '.weibo.cn',
      'ticket': '.sina.com.cn'
    });
  });
  test('desktop renewal succeeds during a pause and clears it', () async {
    desktop.requests.noteRateLimit();
    expect(await renewer(attempt: (_, __) async => true).renewDesktop('123'),
        isTrue);
    expect(desktop.requests.isRateLimited, isFalse);
  });

  test('foreground recheck repairs WebKit eviction without expiring', () async {
    const names = ['SUB', 'SSOLoginState', 'MLOGIN', 'XSRF-TOKEN', 'SUBP'];
    store.cookies = [
      for (final name in names)
        Cookie(name: name, value: name, isSessionOnly: name != 'SUBP')
    ];
    final account = AccountSession(
        session: mobile, getJson: (_) async => config(true), now: () => now);
    addTearDown(account.dispose);
    await account.restore();
    final states = <AccountStatus>[];
    account.addListener(() => states.add(account.status));
    store.cookies.removeWhere((c) => c.isSessionOnly == true);
    now = now.add(const Duration(minutes: 6));
    await account.recheck(DiagnosticTarget.foreground);
    expect(store.cookies.map((c) => c.name), unorderedEquals(names));
    expect(states, [AccountStatus.authenticated]);
  });
  for (final reason in [
    'logged out',
    'rejected',
    'expired SUB',
    'wrong uid',
    'rate limited'
  ]) {
    test('account renewal on $reason', () async {
      var attempts = 0, requests = 0;
      if (reason == 'expired SUB')
        store.cookies = [Cookie(name: 'SUB', value: 'old', expiresDate: 1)];
      final r = renewer(attempt: (site, uid) async {
        attempts++;
        store.cookies = [Cookie(name: 'SUB', value: 'fresh')];
        await mobile.restore();
        return true;
      });
      final account = AccountSession(
          session: mobile,
          knownUid: () => '123',
          silentRenew: r.renewMobile,
          getJson: (_) async {
            requests++;
            if (attempts == 0 && ['rejected', 'rate limited'].contains(reason))
              throw FeedException('error',
                  needsSession: true, rateLimited: reason == 'rate limited');
            return config(attempts > 0,
                uid: reason == 'wrong uid' ? '456' : '123');
          });
      addTearDown(account.dispose);
      final states = <AccountStatus>[];
      account.addListener(() => states.add(account.status));
      await account.restore();
      expect(attempts, reason == 'rate limited' ? 0 : 1);
      expect(
          requests, ['expired SUB', 'rate limited'].contains(reason) ? 1 : 2);
      expect(states, isNot(contains(AccountStatus.expired)));
      expect(
          account.status,
          ['wrong uid', 'rate limited'].contains(reason)
              ? AccountStatus.unavailable
              : AccountStatus.authenticated);
    });
  }
  test('failed renewal expires and cools down for ten minutes', () async {
    var calls = 0;
    final r = renewer(attempt: (_, __) async {
      calls++;
      return false;
    });
    final account = AccountSession(
        session: mobile,
        knownUid: () => '123',
        silentRenew: r.renewMobile,
        getJson: (_) async => config(false));
    addTearDown(account.dispose);
    await account.restore();
    expect(account.status, AccountStatus.expired);
    now = now.add(const Duration(minutes: 9));
    await account.restore();
    expect(calls, 1);
    now = now.add(const Duration(minutes: 1));
    await account.restore();
    expect(calls, 2);
  });
  for (final existing in [false, true]) {
    test(
        'unverified cookies inherit ${existing ? "existing" : "new"} SSO limits',
        () async {
      mobile.dispose();
      final scope = RequestScope(() => mobile.loginFingerprint);
      mobile = WebSession(store: store, requestScope: scope);
      store.cookies = [
        Cookie(name: 'SUB', value: 'unverified'),
        Cookie(name: 'SUBP', value: 'persistent'),
      ];
      await mobile.restore();
      expect(mobile.loginFingerprint, isNotNull);
      final owner = scope.forRenewal('123');
      expect(mobile.requests, isNot(same(owner)));
      if (existing) owner.noteRateLimit(const Duration(minutes: 5));
      final controller = _Controller(store, '123')
        ..loginResult = {'rateLimited': true, 'retryAfterSeconds': 300.0};
      final r = renewer(create: () => _View(controller));
      expect(await r.renewMobile('123'), isFalse);
      expect(controller.urls, hasLength(existing ? 0 : 1));
      expect(owner.remainingServerPause, isNotNull);
      expect(mobile.requests.isRateLimited, isTrue);
    });
  }

  test('a throttled SSO identity response never tries another login URL',
      () async {
    store.cookies = [Cookie(name: 'SUBP', value: 'persistent')];
    final controller = _Controller(store, '123')
      ..loginResult = {'rateLimited': true, 'retryAfterSeconds': 300};
    final view = _View(controller);
    final r = renewer(create: () => view);
    expect(await r.renewMobile('123'), isFalse);
    expect(controller.urls, hasLength(1));
    expect(r.lastMobileTransient, isTrue);
    expect(mobile.requests.isRateLimited, isTrue);
    expect(await r.renewMobile('123'), isFalse);
    expect(controller.urls, hasLength(1));
    expect(view.closed, isTrue);
  });

  test('a deferred renewal keeps the account recoverable', () async {
    store.cookies = [];
    mobile.requests.noteRateLimit(null, true);
    final r = renewer(attempt: (_, __) async => fail('paused'));
    final account = AccountSession(
      session: mobile,
      knownUid: () => '123',
      getJson: (_) async => fail('not logged in'),
      silentRenew: r.renewMobile,
      wasRenewTransient: () => r.lastMobileTransient,
    );
    addTearDown(account.dispose);
    await account.restore();
    expect(account.status, AccountStatus.unavailable);
  });

  test('same requests coalesce and different sites serialize', () async {
    final gate = Completer<bool>();
    final sites = <WeiboSite>[];
    final r = renewer(attempt: (site, uid) {
      sites.add(site);
      return gate.future;
    });
    final a = r.renewMobile('123'),
        b = r.renewMobile('123'),
        c = r.renewDesktop('123');
    await Future<void>.delayed(Duration.zero);
    expect(sites, [WeiboSite.mobile]);
    gate.complete(true);
    expect(await Future.wait([a, b, c]), [true, true, true]);
    expect(sites, [WeiboSite.mobile, WeiboSite.desktop]);
  });
  test('no cross-site credential skips launch and starts cooldown', () async {
    final views = <_View>[];
    final r = renewer(create: () {
      final v = _View(_Controller(store, '123'));
      views.add(v);
      return v;
    });
    expect(await r.renewMobile('123'), isFalse);
    store.cookies.add(Cookie(name: 'SUBP', value: 'persistent'));
    expect(await r.renewMobile('123'), isFalse);
    expect(views, isEmpty);
    now = now.add(const Duration(minutes: 10));
    expect(await r.renewMobile('123'), isTrue);
    expect(views.single.closed, isTrue);
    expect(mobile.snapshot.cookieHeader, 'SUB=123');
  });
  test('wrong UID cannot survive a later restore when SUB was missing',
      () async {
    store.cookies = [Cookie(name: 'SUBP', value: 'persistent')];
    final view = _View(_Controller(store, '456'));
    expect(await renewer(create: () => view).renewMobile('123'), isFalse);
    await mobile.restore();
    expect(mobile.loginFingerprint, isNull);
    expect(mobile.snapshot.cookieHeader, 'SUBP=persistent');
  });

  test('invalid identities, stale generations and disposal cannot renew',
      () async {
    final gate = Completer<bool>();
    final started = Completer<void>();
    final r = renewer(attempt: (site, uid) {
      started.complete();
      return gate.future;
    });
    expect(await r.renewMobile('0'), isFalse);
    final result = r.renewMobile('123');
    await started.future;
    await desktop.clear();
    gate.complete(true);
    expect(await result, isFalse);
    r.dispose();
    expect(await r.renewDesktop('123'), isFalse);
  });

  test(
      'desktop newlogin waits for redirect and checks UID only on the next landing',
      () async {
    final controller = _Controller(desktopStore, '123', desktop: true);
    final view = _View(controller);
    expect(await renewer(create: () => view).renewDesktop('123'), isTrue);
    expect(controller.urls, hasLength(2));
    expect(controller.urls.last,
        startsWith('https://passport.weibo.com/visitor/visitor?'));
    expect(controller.checks.single, {
      'origin': 'https://weibo.com',
      'path': '/ajax/statuses/config',
      'mobile': false,
      'expectedUid': '123',
    });
    expect(desktop.snapshot.cookieHeader, 'SUB=123');
    expect(mobile.snapshot.cookieHeader, 'SUB=old-test-session');
    expect(view.closed, isTrue);
  });

  test('wrong WebView UID never replaces the known jar', () async {
    store.cookies.add(Cookie(name: 'SUBP', value: 'persistent'));
    await mobile.restore();
    final before = mobile.snapshot;
    final view = _View(_Controller(store, '456'));
    expect(await renewer(create: () => view).renewMobile('123'), isFalse);
    expect(view.webViewController.urls, hasLength(2));
    expect(view.closed, isTrue);
    expect(mobile.generation, before.generation);
    expect(mobile.snapshot.cookieHeader, before.cookieHeader);
    expect(store.cookies.firstWhere((c) => c.name == 'SUB').value,
        'old-test-session');
  });
  test(
      'SSO filters, deduplicates by path, restores missing scopes and survives account merge',
      () async {
    const cn = 'https://passport.weibo.cn/',
        com = 'https://passport.weibo.com/',
        sina = 'https://login.sina.com.cn/';
    Cookie cookie(String domain,
            {String value = 'v', String path = '/', int? expiry}) =>
        Cookie(
            name: 'ALF',
            value: value,
            domain: domain,
            path: path,
            expiresDate: expiry);
    port.jars[cn] = [
      cookie('.WEIBO.CN'),
      cookie('weibo.cn'),
      cookie('weibo.cn', path: '/sso'),
      cookie('evilweibo.cn'),
      cookie('passport.weibo.cn', value: 'deleted'),
      cookie('visitor.passport.weibo.cn', expiry: 1)
    ];
    port.jars[com] = [cookie('passport.weibo.com')];
    port.jars[sina] = [cookie('.sina.com.cn')];
    final cookies = await vault.captureFromNative();
    expect(cookies, hasLength(4));
    port.jars.clear();
    port.jars[cn] = [cookie('weibo.cn', value: 'new')];
    await vault.restoreToNative();
    expect(port.writes, unorderedEquals([cn, com, sina]));
    expect(port.jars[cn]!.last.path, '/sso');
    final saved = SavedAccountsStore(storage: _Storage());
    SavedAccount account(String name) => SavedAccount(
        uid: '123',
        screenName: name,
        avatarUrl: null,
        mobileCookies: store.cookies,
        desktopCookies: [],
        ssoCookies: cookies,
        loginFingerprint: WebSession.fingerprint(store.cookies)!,
        updatedAt: now);
    expect(
        SavedAccount.fromJson(account('A').toJson()..remove('ssoCookies'))
            .ssoCookies,
        isEmpty);
    await saved.upsert(account('A'));
    await saved.upsert(account(''));
    final loaded = (await saved.load()).single;
    expect(loaded.screenName, 'A');
    expect(loaded.ssoCookies, hasLength(4));
    await vault.clear();
    expect(await vault.readStored(), isEmpty);
    await vault.restoreToNative(loaded.ssoCookies);
    expect(await vault.readStored(), hasLength(4));
  });

  test('native read failure after a response cookie write keeps it in memory',
      () async {
    final failing = _ReadFailingStore();
    final session = WebSession(store: failing, backup: MemoryBackup());
    addTearDown(session.dispose);
    await session.restore();
    expect(session.persistenceFailed, isFalse);
    failing.failReads = true;
    await session.acceptResponseCookies(
        [io.Cookie('SUB', 'fresh')..domain = '.weibo.cn'], session.generation);
    expect(session.snapshot.cookieHeader, 'SUB=fresh');
    expect(session.persistenceFailed, isTrue);
  });
}
