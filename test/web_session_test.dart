import 'dart:async';
import 'dart:io' as io;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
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
