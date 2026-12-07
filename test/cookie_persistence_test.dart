import 'dart:async';
import 'dart:io' as io;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/session/cookie_backup.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'package:flutterweibo/session/weibo_transport.dart';
import 'web_session_test.dart';

class MemoryBackup implements CookieBackup {
  List<Cookie> cookies = [];
  @override
  Future<List<Cookie>> read() async => cookies;
  @override
  Future<void> write(List<Cookie> value) async {
    cookies = List.of(value);
  }

  @override
  Future<void> clear() async {
    cookies = [];
  }
}

class RestorableStore extends MemoryCookieStore {
  @override
  Future<void> write(io.Cookie c) async {
    cookies.removeWhere((item) => item.name == c.name);
    cookies.add(Cookie(
        name: c.name,
        value: c.value,
        domain: c.domain,
        path: c.path,
        expiresDate: c.expires?.millisecondsSinceEpoch,
        isSecure: c.secure,
        isHttpOnly: c.httpOnly));
  }
}

void main() {
  test('new process restores a saved session cookie with no WebView', () async {
    final backup = MemoryBackup();
    final initial = WebSession(store: RestorableStore(), backup: backup);
    await initial.restore();
    initial.dispose();
    final native = RestorableStore()..cookies = [];
    final fresh = WebSession(store: native, backup: backup);
    addTearDown(fresh.dispose);
    expect(await fresh.restore(), isTrue);
    expect(fresh.snapshot.cookieHeader, 'SUB=old-test-session');
    await fresh.clear();
    final next = WebSession(store: native, backup: backup);
    addTearDown(next.dispose);
    expect(await next.restore(), isFalse);
    expect(backup.cookies, isEmpty);
  });
  test('does not restore expired cookies or replace newer native cookies',
      () async {
    final backup = MemoryBackup()
      ..cookies = [
        Cookie(name: 'SUB', value: 'old', domain: '.weibo.cn'),
        Cookie(name: 'expired', value: 'expired', expiresDate: 1),
        Cookie(name: 'wrong', value: 'wrong', domain: '.weibo.com'),
      ];
    final native = RestorableStore();
    final session = WebSession(store: native, backup: backup);
    addTearDown(session.dispose);
    await session.restore();
    expect(session.snapshot.cookieHeader, 'SUB=old-test-session');
  });
  test('clear during backup read cannot resurrect deleted credentials',
      () async {
    final backup = SlowBackup();
    final native = RestorableStore()..cookies = [];
    final session = WebSession(store: native, backup: backup);
    addTearDown(session.dispose);
    final reading = session.restore();
    await backup.started.future;
    final clearing = session.clear();
    backup.pending.complete([Cookie(name: 'SUB', value: 'stale')]);
    await reading;
    await clearing;
    expect(session.hasCookies, isFalse);
    expect(backup.cookies, isEmpty);
    expect(native.cookies, isEmpty);
  });
  test('server cookie updates are backed up before the next app launch',
      () async {
    final backup = MemoryBackup();
    final session = WebSession(store: RestorableStore(), backup: backup);
    addTearDown(session.dispose);
    await session.restore();
    await session.acceptResponseCookies(
        [io.Cookie('SUB', 'updated')], session.generation);
    expect(backup.cookies.single.value, 'updated');
  });
  test('secure save failure does not erase native cookies and can be retried',
      () async {
    final backup = FailingBackup();
    final session = WebSession(store: RestorableStore(), backup: backup);
    addTearDown(session.dispose);
    await session.restore();
    expect(session.persistenceFailed, isTrue);
    expect(session.hasCookies, isTrue);
    backup.fail = false;
    expect(await session.restore(), isTrue);
    expect(session.persistenceFailed, isFalse);
    expect(backup.cookies, isNotEmpty);
  });
  test('failed native hydration preserves the only saved cookie for retry',
      () async {
    final backup = MemoryBackup()
      ..cookies = [Cookie(name: 'SUB', value: 'saved')];
    final native = FailingNative()..cookies = [];
    final session = WebSession(store: native, backup: backup);
    addTearDown(session.dispose);
    expect(await session.restore(), isFalse);
    expect(session.restoreFailed, isTrue);
    expect(backup.cookies.single.value, 'saved');
    native.fail = false;
    expect(await session.restore(), isTrue);
    expect(session.snapshot.cookieHeader, 'SUB=saved');
  });
  test('older WebView reads cannot erase a known expiry or SameSite', () async {
    final expiry =
        DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch;
    final backup = MemoryBackup()
      ..cookies = [
        Cookie(
            name: 'SUB',
            value: 'saved',
            expiresDate: expiry,
            sameSite: HTTPCookieSameSitePolicy.LAX)
      ];
    final native = RestorableStore()
      ..cookies = [Cookie(name: 'SUB', value: 'saved')];
    final session = WebSession(store: native, backup: backup);
    addTearDown(session.dispose);
    await session.restore();
    expect(backup.cookies.single.expiresDate, expiry);
    expect(backup.cookies.single.sameSite, HTTPCookieSameSitePolicy.LAX);
  });
  test('complete native metadata can change a cookie back to session only',
      () async {
    final backup = MemoryBackup()
      ..cookies = [Cookie(name: 'SUB', value: 'saved', expiresDate: 1)];
    final native = RestorableStore()
      ..cookies = [Cookie(name: 'SUB', value: 'saved', isSessionOnly: true)];
    final session = WebSession(store: native, backup: backup);
    addTearDown(session.dispose);
    expect(await session.restore(), isTrue);
    expect(backup.cookies.single.expiresDate, isNull);
  });
  test('backup delete failure still clears native cookies and reports failure',
      () async {
    final backup = DeleteFailingBackup();
    final native = RestorableStore();
    final session = WebSession(store: native, backup: backup);
    addTearDown(session.dispose);
    await session.restore();
    await expectLater(session.clear(), throwsA(isA<Exception>()));
    expect(native.cookies, isEmpty);
    expect(session.hasCookies, isFalse);
  });
  test('desktop request scope cannot receive mobile cookies and vice versa',
      () {
    final desktop = Uri.parse('https://weibo.com/ajax/feed/friendstimeline');
    expect(isWeiboApiUri(desktop), isFalse);
    expect(isWeiboApiUri(desktop, site: WeiboSite.desktop), isTrue);
    for (final url in [
      'https://m.weibo.cn/api/config',
      'http://weibo.com/ajax/feed/friendstimeline',
      'https://weibo.com:8443/ajax/feed/friendstimeline',
      'https://weibo.com/ajax/other'
    ]) {
      expect(isWeiboApiUri(Uri.parse(url), site: WeiboSite.desktop), isFalse);
    }
  });
}

class SlowBackup extends MemoryBackup {
  final started = Completer<void>();
  final pending = Completer<List<Cookie>>();
  @override
  Future<List<Cookie>> read() {
    started.complete();
    return pending.future;
  }
}

class FailingBackup extends MemoryBackup {
  bool fail = true;
  @override
  Future<void> write(List<Cookie> cookies) async {
    if (fail) throw StateError('synthetic storage unavailable');
    await super.write(cookies);
  }
}

class FailingNative extends RestorableStore {
  bool fail = true;
  @override
  Future<void> write(io.Cookie c) async {
    if (fail) throw StateError('synthetic native write failure');
    await super.write(c);
  }
}

class DeleteFailingBackup extends MemoryBackup {
  @override
  Future<void> clear() async => throw StateError('synthetic delete failure');
}
