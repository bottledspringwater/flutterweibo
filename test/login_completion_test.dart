import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/session/login_completion.dart';

void main() {
  test('a covered route during save can resume instead of completing invisibly',
      () async {
    var active = true, returns = 0, saves = 0;
    final saving = Completer<void>();
    final saved = Completer<bool>();
    final login = LoginCompletion(
        verify: () async => true,
        canComplete: () => active,
        save: () {
          saves++;
          if (saves == 1) {
            saving.complete();
            return saved.future;
          }
          return Future.value(true);
        },
        onCompleted: () {
          returns++;
        });
    addTearDown(login.dispose);
    final pending = login.check();
    await saving.future;
    active = false;
    saved.complete(true);
    await pending;
    expect(returns, 0);
    expect(login.status, LoginCompletionStatus.waiting);
    active = true;
    await login.check();
    expect(returns, 1);
  });

  test('visitor cookies never save or complete login', () async {
    var saves = 0, returns = 0;
    final login = LoginCompletion(
        verify: () async => false,
        save: () async {
          saves++;
          return true;
        },
        onCompleted: () {
          returns++;
        });
    addTearDown(login.dispose);
    await login.check();
    expect(login.status, LoginCompletionStatus.waiting);
    expect(saves, 0);
    expect(returns, 0);
  });
  test('verified login only returns after durable cookie save succeeds',
      () async {
    var saved = false, returns = 0;
    final login = LoginCompletion(
        verify: () async => true,
        save: () async => saved,
        onCompleted: () {
          returns++;
        });
    addTearDown(login.dispose);
    await login.check();
    expect(login.status, LoginCompletionStatus.saveFailed);
    expect(returns, 0);
    saved = true;
    await login.check();
    await login.check();
    expect(login.status, LoginCompletionStatus.completed);
    expect(returns, 1);
  });
  test('network failures retain login page and allow a later check', () async {
    var fail = true, returns = 0;
    final login = LoginCompletion(
        verify: () async {
          if (fail) throw TimeoutException('offline');
          return true;
        },
        save: () async => true,
        onCompleted: () {
          returns++;
        });
    addTearDown(login.dispose);
    await login.check();
    expect(login.status, LoginCompletionStatus.verificationFailed);
    expect(returns, 0);
    fail = false;
    await login.check();
    expect(returns, 1);
  });
  test('multiple page events cannot overlap checks or pop twice', () async {
    final response = Completer<bool>();
    var checks = 0, returns = 0;
    final login = LoginCompletion(
        verify: () {
          checks++;
          return response.future;
        },
        save: () async => true,
        onCompleted: () {
          returns++;
        });
    addTearDown(login.dispose);
    final pending = login.check();
    await login.check();
    expect(checks, 1);
    response.complete(true);
    await pending;
    await login.check();
    expect(returns, 1);
  });
  test('leaving the page discards a late authentication result', () async {
    final response = Completer<bool>();
    var saves = 0, returns = 0;
    final login = LoginCompletion(
        verify: () => response.future,
        save: () async {
          saves++;
          return true;
        },
        onCompleted: () {
          returns++;
        });
    final pending = login.check();
    login.dispose();
    response.complete(true);
    await pending;
    expect(saves, 0);
    expect(returns, 0);
  });
  test('navigation or backgrounding cancels pending auto-return', () async {
    final saved = Completer<bool>();
    final saving = Completer<void>();
    var returns = 0;
    final login = LoginCompletion(
        verify: () async => true,
        save: () {
          saving.complete();
          return saved.future;
        },
        onCompleted: () {
          returns++;
        });
    addTearDown(login.dispose);
    final pending = login.check();
    await saving.future;
    login.invalidate();
    saved.complete(true);
    await pending;
    expect(returns, 0);
    expect(login.status, LoginCompletionStatus.waiting);
  });
}
