import 'dart:async';
import 'dart:io' as io;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/session/cookie_backup.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/session_page.dart';

class MemoryCookieStore extends SessionCookieStore {
  List<Cookie> cookies = [Cookie(name: 'SUB', value: 'old-test-session')];
  final writes = <String>[];
  Completer<void>? writeStarted;
  Completer<void>? pendingWrite;
  @override
  Future<List<Cookie>> read(InAppWebViewController? controller) async =>
      cookies;
  @override
  Future<String> userAgent() async => 'test-user-agent';
  @override
  Future<void> write(io.Cookie cookie) async {
    writeStarted?.complete();
    if (pendingWrite != null) await pendingWrite!.future;
    writes.add(cookie.name);
  }

  @override
  Future<bool> clear() async {
    cookies = [];
    return true;
  }
}

void main() {
  test('web session handoff rejects late cookies and pauses API snapshots',
      () async {
    final store = MemoryCookieStore();
    final session = WebSession(store: store);
    addTearDown(session.dispose);
    await session.restore();
    final previous = session.snapshot;
    await session.beginWebFlow();
    expect(() => session.snapshot, throwsA(isA<FeedException>()));
    await session.acceptResponseCookies(
        [io.Cookie('SUB', 'late-old-test-session')], previous.generation);
    expect(store.writes, isEmpty);
    store.cookies = [Cookie(name: 'SUB', value: 'replacement-test-session')];
    session.endWebFlow();
    await session.restore();
    expect(session.snapshot.cookieHeader, 'SUB=replacement-test-session');
    expect(session.generation, greaterThan(previous.generation));
  });

  test('already started native writes finish before the new WebView starts',
      () async {
    final store = MemoryCookieStore()
      ..writeStarted = Completer<void>()
      ..pendingWrite = Completer<void>();
    final session = WebSession(store: store);
    addTearDown(session.dispose);
    await session.restore();
    final previous = session.snapshot;
    final writing = session.acceptResponseCookies(
        [io.Cookie('SUB', 'old-test-session')], previous.generation);
    await store.writeStarted!.future;
    var readyToOpenWebView = false;
    final handoff =
        session.beginWebFlow().then((_) => readyToOpenWebView = true);
    await Future<void>.delayed(Duration.zero);
    expect(readyToOpenWebView, isFalse);
    store.pendingWrite!.complete();
    await writing;
    await handoff;
    expect(readyToOpenWebView, isTrue);
    expect(store.writes, ['SUB']);
    await session.acceptResponseCookies(
        [io.Cookie('SUB', 'late-test-session')], previous.generation);
    expect(store.writes, ['SUB']);
  });

  testWidgets(
      'back during handoff never starts a WebView on the outgoing route',
      (tester) async {
    final store = MemoryCookieStore()
      ..writeStarted = Completer<void>()
      ..pendingWrite = Completer<void>();
    final session = WebSession(store: store);
    addTearDown(session.dispose);
    await session.restore();
    final writing = session.acceptResponseCookies(
        [io.Cookie('SUB', 'old-test-session')], session.snapshot.generation);
    await store.writeStarted!.future;
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Builder(
            builder: (context) => Scaffold(
                body: TextButton(
                    onPressed: () => Navigator.of(context).push<bool>(
                        MaterialPageRoute(
                            builder: (_) => SessionPage(session: session))),
                    child: const Text('会话'))))));
    await tester.tap(find.text('会话'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('微博登录'), findsOneWidget);
    expect(find.text('保存会话并返回'), findsNothing);
    await tester.tap(find.byType(BackButton));
    await tester.pump();
    store.pendingWrite!.complete();
    await writing;
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(InAppWebView, skipOffstage: false), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('会话'), findsOneWidget);
  });

  test('acceptResponseCookies ignores individual rejected cookie writes without failing',
      () async {
    final store = _RejectingWriteStore();
    final session = WebSession(store: store);
    addTearDown(session.dispose);
    await session.restore();

    await session.acceptResponseCookies([
      io.Cookie('BAD', 'v1')..domain = '.weibo.cn',
      io.Cookie('SUB', 'fresh-sub')..domain = '.weibo.cn',
    ], session.generation);

    expect(store.writes, ['SUB']);
    expect(session.hasCookies, isTrue);
  });

  test(
      'restore restores usable backup cookie when native store only holds an expired cookie of the same name',
      () async {
    final store = _BackupTestStore([
      Cookie(
        name: 'SUB',
        value: 'expired-native',
        domain: '.weibo.cn',
        path: '/',
        expiresDate: DateTime.now()
            .subtract(const Duration(hours: 1))
            .millisecondsSinceEpoch,
      ),
    ]);
    final future = DateTime.now()
        .add(const Duration(days: 7))
        .millisecondsSinceEpoch;
    final backup = _MemoryCookieBackup([
      Cookie(
        name: 'SUB',
        value: 'fresh-backup',
        domain: '.weibo.cn',
        path: '/',
        expiresDate: future,
      ),
    ]);
    final session = WebSession(store: store, backup: backup);
    addTearDown(session.dispose);

    expect(await session.restore(), isTrue);
    expect(store.restoredNames, ['SUB']);
    expect(session.snapshot.cookieHeader, 'SUB=fresh-backup');
  });

  test(
      'acceptResponseCookies preserves usable SUB when native store drops it during non-SUB update, unless server clears SUB',
      () async {
    final future = DateTime.now().add(const Duration(days: 7));
    final initialSub = Cookie(
      name: 'SUB',
      value: 'valid-sub',
      domain: '.weibo.cn',
      path: '/',
      expiresDate: future.millisecondsSinceEpoch,
    );
    final store = _DropSubOnWriteStore([initialSub]);
    final backup = _MemoryCookieBackup([initialSub]);
    final session = WebSession(store: store, backup: backup);
    addTearDown(session.dispose);

    await session.restore();
    expect(session.loginFingerprint, isNotNull);

    await session.acceptResponseCookies([
      io.Cookie('XSRF-TOKEN', 'token-1')
        ..domain = 'm.weibo.cn'
        ..path = '/'
        ..expires = future,
    ], session.generation);

    expect(store.restoredNames, contains('SUB'));
    expect(WebSession.fingerprint(backup.saved), isNotNull);
    expect(session.snapshot.cookieHeader, contains('SUB=valid-sub'));

    await session.acceptResponseCookies([
      io.Cookie('SUB', '')
        ..domain = '.weibo.cn'
        ..path = '/'
        ..expires = DateTime.now().subtract(const Duration(days: 1)),
    ], session.generation);

    expect(session.loginFingerprint, isNull);
    expect(WebSession.fingerprint(backup.saved), isNull);
  });
}

class _RejectingWriteStore extends MemoryCookieStore {
  @override
  Future<void> write(io.Cookie cookie) async {
    if (cookie.name == 'BAD') {
      throw const FeedException('cookie write rejected');
    }
    await super.write(cookie);
  }
}

class _BackupTestStore extends MemoryCookieStore {
  _BackupTestStore(List<Cookie> initial) {
    cookies = List.of(initial);
  }

  final restoredNames = <String>[];

  @override
  Future<void> restoreCookie(Cookie cookie) async {
    restoredNames.add(cookie.name);
    cookies = [
      ...cookies.where((c) => c.name != cookie.name),
      cookie,
    ];
  }
}

class _DropSubOnWriteStore extends _BackupTestStore {
  _DropSubOnWriteStore(super.initial);

  @override
  Future<void> write(io.Cookie cookie) async {
    await super.write(cookie);
    // Simulate iOS WebKit dropping SUB while writing an unrelated cookie.
    cookies = cookies.where((c) => c.name != 'SUB').toList();
    if (cookie.expires == null || cookie.expires!.isAfter(DateTime.now())) {
      cookies.add(Cookie(
        name: cookie.name,
        value: cookie.value,
        domain: cookie.domain,
        path: cookie.path,
        expiresDate: cookie.expires?.millisecondsSinceEpoch,
      ));
    }
  }
}

class _MemoryCookieBackup implements CookieBackup {
  _MemoryCookieBackup(List<Cookie> initial) : saved = List.of(initial);

  List<Cookie> saved;

  @override
  Future<List<Cookie>> read() async => List.of(saved);

  @override
  Future<void> write(List<Cookie> cookies) async {
    saved = List.of(cookies);
  }

  @override
  Future<void> clear() async {
    saved = [];
  }
}
