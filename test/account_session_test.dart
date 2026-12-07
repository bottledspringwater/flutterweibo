import 'package:flutterweibo/profile/profile_api.dart';
import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/session/account_session.dart';
import 'package:flutterweibo/diagnostics/diagnostic_log.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'web_session_test.dart' show MemoryCookieStore;

void main() {
  test('a delayed profile cannot replace the new account identity', () async {
    final session = WebSession(store: MemoryCookieStore());
    final previous = Completer<UserProfile>();
    var uid = '123';
    const oldProfile = UserProfile(
        uid: '123', name: '旧账号', description: '', containerId: null);
    const newProfile = UserProfile(
        uid: '456', name: '新账号', description: '', containerId: null);
    final account = AccountSession(
      session: session,
      getJson: (_) async => {
        'ok': 1,
        'data': {'login': true, 'uid': uid}
      },
      fetchProfile: (id) async => id == '123' ? previous.future : newProfile,
    );
    addTearDown(session.dispose);
    addTearDown(account.dispose);

    await account.restore();
    account.invalidate();
    uid = '456';
    await account.restore();
    previous.complete(oldProfile);
    await Future<void>.delayed(Duration.zero);

    expect(account.profile, same(newProfile));
    expect(account.name, newProfile.name);
    account.invalidate();
    expect(account.profile, isNull);
  });

  test(
      'foreground checks expire by age and concurrent rejections share one check',
      () async {
    final session = WebSession(store: MemoryCookieStore());
    var now = DateTime.utc(2026);
    var requests = 0;
    final response = Completer<Map<String, dynamic>>();
    final requested = Completer<void>();
    final log = DiagnosticLog();
    final account = AccountSession(
      session: session,
      diagnostics: log,
      now: () => now,
      getJson: (_) async {
        if (++requests == 1) {
          return {
            'ok': 1,
            'data': {'login': true, 'uid': '123'}
          };
        }
        requested.complete();
        return response.future;
      },
    );
    addTearDown(session.dispose);
    addTearDown(account.dispose);
    await account.restore();
    await account.recheck(DiagnosticTarget.foreground);
    expect(requests, 1);
    now = now.add(const Duration(minutes: 5));
    final check = account.recheck(DiagnosticTarget.foreground);
    await requested.future;
    final duplicate = account.recheck(DiagnosticTarget.requestRejected);
    expect(duplicate, same(check));
    expect(account.isLoggedIn, isTrue);
    response.complete({
      'ok': 1,
      'data': {'login': false}
    });
    await check;
    expect(account.status, AccountStatus.expired);
    expect(account.uid, isNull);
    expect(session.hasCookies, isTrue);
    expect(requests, 2);
    expect(log.snapshot().last, containsPair('outcome', 'expired'));
  });

  test(
      'a rejected request triggers revalidation immediately, then cools down on failure',
      () async {
    final session = WebSession(store: MemoryCookieStore());
    var requests = 0;
    final account = AccountSession(
        session: session,
        getJson: (_) async {
          if (++requests > 1) throw TimeoutException('offline');
          return {
            'ok': 1,
            'data': {'login': true, 'uid': '123'}
          };
        });
    addTearDown(session.dispose);
    addTearDown(account.dispose);
    await account.restore();
    await account.recheck(DiagnosticTarget.requestRejected);
    expect(account.status, AccountStatus.unavailable);
    expect(session.hasCookies, isTrue);
    await account.recheck(DiagnosticTarget.requestRejected);
    expect(requests, 2);
  });

  test(
      'local restoration is exposed before slow identity verification without granting login',
      () async {
    final session = WebSession(store: MemoryCookieStore());
    final response = Completer<Map<String, dynamic>>();
    final requested = Completer<void>();
    var localReady = false;
    final account = AccountSession(
        session: session,
        getJson: (_) {
          expect(localReady, isTrue);
          requested.complete();
          return response.future;
        });
    final restoring = account.restore(onLocalRestored: () async {
      expect(session.loginFingerprint, isNotNull);
      expect(account.isLoggedIn, isFalse);
      localReady = true;
    });
    await requested.future;
    expect(account.status, AccountStatus.restoring);
    response.complete({
      'ok': 1,
      'data': {'login': true, 'uid': '123'}
    });
    await restoring;
    expect(account.isLoggedIn, isTrue);
    account.dispose();
    session.dispose();
  });

  test('invalidated local restoration cannot start an old identity request',
      () async {
    final session = WebSession(store: MemoryCookieStore());
    final local = Completer<void>();
    final entered = Completer<void>();
    var requests = 0;
    final account = AccountSession(
        session: session,
        getJson: (_) async {
          requests++;
          return {
            'ok': 1,
            'data': {'login': true, 'uid': '123'}
          };
        });
    final restoring = account.restore(onLocalRestored: () {
      entered.complete();
      return local.future;
    });
    await entered.future;
    account.invalidate();
    local.complete();
    await restoring;
    expect(requests, 0);
    expect(account.isLoggedIn, isFalse);
    account.dispose();
    session.dispose();
  });

  test('profile name loads asynchronously and is cleared on logout', () async {
    final session = WebSession(store: MemoryCookieStore());
    final name = Completer<String>();
    final account = AccountSession(
        session: session,
        getJson: (_) async => {
              'ok': 1,
              'data': {'login': true, 'uid': '123'}
            },
        fetchName: (uid) {
          expect(uid, '123');
          return name.future;
        });
    await account.restore();
    expect(account.isLoggedIn, true);
    name.complete('测试昵称');
    await Future<void>.delayed(Duration.zero);
    expect(account.name, '测试昵称');
    account.invalidate();
    expect(account.name, isNull);
    account.dispose();
    session.dispose();
  });
  test('late username cannot return after logout', () async {
    final session = WebSession(store: MemoryCookieStore());
    final name = Completer<String>();
    final account = AccountSession(
        session: session,
        getJson: (_) async => {
              'ok': 1,
              'data': {'login': true, 'uid': '123'}
            },
        fetchName: (_) => name.future);
    await account.restore();
    account.invalidate();
    name.complete('old');
    await Future<void>.delayed(Duration.zero);
    expect(account.name, isNull);
    account.dispose();
    session.dispose();
  });
  test(
      'every web session handoff invalidates identity and verifies the new account',
      () async {
    final session = WebSession(store: MemoryCookieStore());
    var uid = '123';
    final account = AccountSession(
        session: session,
        getJson: (_) async => {
              'ok': 1,
              'data': {'login': true, 'uid': uid}
            });
    addTearDown(account.dispose);
    addTearDown(session.dispose);
    await account.restore();
    await session.beginWebFlow();
    expect(account.isLoggedIn, isFalse);
    expect(account.uid, isNull);
    session.endWebFlow();
    uid = '456';
    await account.restore();
    expect(account.isLoggedIn, isTrue);
    expect(account.uid, '456');
  });
  test('a fresh app restores stored cookies then verifies account identity',
      () async {
    final store = MemoryCookieStore();
    final previous = WebSession(store: store);
    await previous.restore();
    previous.dispose();
    final session = WebSession(store: store);
    final account = AccountSession(
        session: session,
        getJson: (uri) async {
          expect(uri.toString(), 'https://m.weibo.cn/api/config');
          expect(session.snapshot.cookieHeader, contains('SUB='));
          return {
            'ok': 1,
            'data': {'login': true, 'uid': '123'}
          };
        });
    addTearDown(account.dispose);
    addTearDown(session.dispose);
    await account.restore();
    expect(account.isLoggedIn, isTrue);
    expect(account.uid, '123');
  });
  test('visitor cookies do not establish an authenticated account', () async {
    final session = WebSession(store: MemoryCookieStore());
    final account = AccountSession(
        session: session,
        getJson: (_) async => {
              'ok': 1,
              'data': {'login': false}
            });
    addTearDown(account.dispose);
    addTearDown(session.dispose);
    await account.restore();
    expect(account.status, AccountStatus.guest);
  });
  test('network failure retains cookies and can be retried', () async {
    final session = WebSession(store: MemoryCookieStore());
    var fail = true;
    final account = AccountSession(
        session: session,
        getJson: (_) async {
          if (fail) throw TimeoutException('offline');
          return {
            'ok': 1,
            'data': {'login': 1, 'uid': 123}
          };
        });
    addTearDown(account.dispose);
    addTearDown(session.dispose);
    await account.restore();
    expect(account.status, AccountStatus.unavailable);
    expect(session.hasCookies, isTrue);
    fail = false;
    await account.restore();
    expect(account.isLoggedIn, isTrue);
  });
  test('late verification cannot restore an account after logout', () async {
    final session = WebSession(store: MemoryCookieStore());
    final response = Completer<Map<String, dynamic>>();
    final started = Completer<void>();
    final account = AccountSession(
        session: session,
        getJson: (_) {
          started.complete();
          return response.future;
        });
    addTearDown(account.dispose);
    addTearDown(session.dispose);
    final pending = account.restore();
    await started.future;
    account.invalidate();
    await session.clear();
    response.complete({
      'ok': 1,
      'data': {'login': true, 'uid': '123'}
    });
    await pending;
    expect(account.status, AccountStatus.guest);
    expect(account.uid, isNull);
  });
}
