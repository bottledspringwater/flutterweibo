import 'dart:async';
import 'dart:io' as io;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/session/login_sessions.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'cookie_persistence_test.dart';

void main() {
  test('shared native jar drains an old desktop write before opening new login',
      () async {
    final jar = <Cookie>[];
    final mobileStore = SharedStore(jar);
    final desktopStore = SharedStore(jar);
    final mobile = WebSession(store: mobileStore);
    final desktop = WebSession(store: desktopStore, site: WeiboSite.desktop);
    addTearDown(mobile.dispose);
    addTearDown(desktop.dispose);
    final gate = Completer<void>();
    desktopStore.gate = gate;
    final writing = desktop.acceptResponseCookies(
        [io.Cookie('SUB', 'old')..domain = '.weibo.com'], desktop.generation);
    await desktopStore.started.future;
    var opened = false;
    final replacing = LoginSessions([mobile, desktop]).replace(() async {
      opened = true;
      expect(jar, isEmpty);
    });
    await Future<void>.delayed(Duration.zero);
    expect(opened, false);
    gate.complete();
    await Future.wait([writing, replacing]);
    expect(opened, true);
    expect(jar, isEmpty);
  });
  test('new login clears both backups and jars before loading any webpage',
      () async {
    final mobileStore = RestorableStore();
    final desktopStore = RestorableStore();
    final mobileBackup = MemoryBackup();
    final desktopBackup = MemoryBackup();
    final mobile = WebSession(store: mobileStore, backup: mobileBackup);
    final desktop = WebSession(
        store: desktopStore, backup: desktopBackup, site: WeiboSite.desktop);
    addTearDown(mobile.dispose);
    addTearDown(desktop.dispose);
    await Future.wait([mobile.restore(), desktop.restore()]);
    final oldMobile = mobile.generation;
    final oldDesktop = desktop.generation;
    await LoginSessions([mobile, desktop]).replace(() async {
      expect(mobileBackup.cookies, isEmpty);
      expect(desktopBackup.cookies, isEmpty);
      expect(mobileStore.cookies, isEmpty);
      expect(desktopStore.cookies, isEmpty);
      await mobile
          .acceptResponseCookies([io.Cookie('SUB', 'stale')], oldMobile);
      await desktop
          .acceptResponseCookies([io.Cookie('SUB', 'stale')], oldDesktop);
      expect(mobileStore.cookies, isEmpty);
      expect(desktopStore.cookies, isEmpty);
      await mobileStore.write(io.Cookie('SUB', 'new-account'));
      await mobile.restore();
    });
    expect(mobile.snapshot.cookieHeader, 'SUB=new-account');
    expect(mobileBackup.cookies.single.value, 'new-account');
    expect(await desktop.restore(), false);
  });

  test('failed deletion prevents login page loading and releases flow locks',
      () async {
    final session =
        WebSession(store: RestorableStore(), backup: DeleteFailingBackup());
    addTearDown(session.dispose);
    var opened = false;
    await expectLater(
        LoginSessions([session]).replace(() async {
          opened = true;
        }),
        throwsA(isA<Exception>()));
    expect(opened, false);
    await session.restore();
    expect(session.status, isNot(contains('正在清除')));
  });

  test('repeated login taps cannot clear a newly opened login flow', () async {
    final session = WebSession(store: RestorableStore());
    addTearDown(session.dispose);
    final login = LoginSessions([session]);
    final gate = Completer<void>();
    var opened = 0;
    Future<void> show() async {
      opened++;
      await gate.future;
    }

    final first = login.replace(show);
    final second = login.replace(show);
    await Future<void>.delayed(Duration.zero);
    expect(opened, 1);
    gate.complete();
    await Future.wait([first, second]);
  });

  test('overlapping activations serialize and install the later jars',
      () async {
    final store = RestorableStore();
    final session = WebSession(store: store);
    addTearDown(session.dispose);
    final login = LoginSessions([session]);
    Cookie sub(String value) =>
        Cookie(name: 'SUB', value: value, domain: '.weibo.cn');
    final first = login.activate([
      [sub('a')]
    ]);
    final second = login.activate([
      [sub('b')]
    ]);
    await Future.wait([first, second]);
    expect(store.cookies.single.value, 'b');
    await session.restore();
    expect(session.snapshot.cookieHeader, 'SUB=b');
  });

  test('queued activation still runs after an earlier activation fails',
      () async {
    final store = RestorableStore();
    final session = WebSession(store: store);
    addTearDown(session.dispose);
    final login = LoginSessions([session]);
    Cookie sub(String value) =>
        Cookie(name: 'SUB', value: value, domain: '.weibo.cn');
    final failing = login.activate([
      [sub('a')]
    ],
        beforeClear: Future<void>.delayed(const Duration(milliseconds: 10), () {
          throw StateError('boom');
        }));
    final recovery = login.activate([
      [sub('b')]
    ]);
    await expectLater(failing, throwsA(isA<Exception>()));
    await recovery;
    expect(store.cookies.single.value, 'b');
    await session.restore();
    expect(session.snapshot.cookieHeader, 'SUB=b');
  });
}

class SharedStore extends SessionCookieStore {
  SharedStore(this.jar);
  final List<Cookie> jar;
  final started = Completer<void>();
  Completer<void>? gate;
  @override
  Future<List<Cookie>> read(InAppWebViewController? controller) async =>
      List.of(jar);
  @override
  Future<String> userAgent() async => 'test';
  @override
  Future<void> write(io.Cookie cookie) async {
    started.complete();
    if (gate != null) await gate!.future;
    jar.add(
        Cookie(name: cookie.name, value: cookie.value, domain: cookie.domain));
  }

  @override
  Future<bool> clear() async {
    jar.clear();
    return true;
  }
}
