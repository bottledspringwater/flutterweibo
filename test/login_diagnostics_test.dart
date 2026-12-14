import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/session/login_diagnostics.dart';

void main() {
  test('partial installation is removed before showing diagnostics as off',
      () async {
    var registered = false;
    final operations = <String>[];
    final toggle = LoginDiagnosticSwitch(install: () async {
      operations.add('install');
      registered = true;
      throw StateError('current page changed during injection');
    }, remove: () async {
      operations.add('remove');
      registered = false;
    });
    addTearDown(toggle.dispose);
    expect(await toggle.setEnabled(true), isFalse);
    expect(registered, isFalse);
    expect(operations, ['install', 'remove']);
    expect(toggle.mode, DiagnosticMode.off);
    expect(toggle.changing, isFalse);
  });

  test('failed removal cannot falsely show diagnostics as disabled', () async {
    var registered = false;
    final toggle = LoginDiagnosticSwitch(install: () async {
      registered = true;
    }, remove: () async {
      throw StateError('native removal failed');
    });
    addTearDown(toggle.dispose);
    expect(await toggle.setEnabled(true), isTrue);
    expect(await toggle.setEnabled(false), isFalse);
    expect(registered, isTrue);
    expect(toggle.mode, DiagnosticMode.unconfirmed);
  });

  test('failed installation and rollback preserve an explicit unknown state',
      () async {
    final toggle = LoginDiagnosticSwitch(install: () async {
      throw StateError('injection failed');
    }, remove: () async {
      throw StateError('rollback failed');
    });
    addTearDown(toggle.dispose);
    expect(await toggle.setEnabled(true), isFalse);
    expect(toggle.mode, DiagnosticMode.unconfirmed);
  });
  test('a captcha stage is not reported as authenticated', () {
    final diagnostics = LoginDiagnostics();
    addTearDown(diagnostics.dispose);
    diagnostics.receive({'kind': 'login', 'phase': 'request'});
    diagnostics.receive({
      'kind': 'login',
      'phase': 'response',
      'status': 200,
      'retcode': '200000',
      'act': 'mfa_1'
    });
    expect(diagnostics.attempts, 1);
    expect(diagnostics.httpStatus, 200);
    expect(diagnostics.resultCode, '200000');
    expect(diagnostics.summary, contains('进一步验证'));
    diagnostics.receive({
      'kind': 'login',
      'phase': 'response',
      'status': 200,
      'retcode': 200000,
      'act': 'goto'
    });
    expect(diagnostics.summary, contains('等待网页返回'));
  });

  test('captures business rejection and network failure separately', () {
    final diagnostics = LoginDiagnostics();
    addTearDown(diagnostics.dispose);
    diagnostics.receive({
      'kind': 'login',
      'phase': 'response',
      'status': 200,
      'retcode': '50111001',
      'act': ''
    });
    expect(diagnostics.resultCode, '50111001');
    expect(diagnostics.summary, contains('未完成登录'));
    diagnostics
        .receive({'kind': 'login', 'phase': 'network_error', 'status': 0});
    expect(diagnostics.httpStatus, 0);
    expect(diagnostics.resultCode, isNull);
    expect(diagnostics.summary, contains('未收到有效响应'));
  });

  test(
      'whitelists numeric metadata and never retains response messages or identity',
      () {
    final logs = <String>[];
    final diagnostics = LoginDiagnostics(onEvent: logs.add);
    addTearDown(diagnostics.dispose);
    diagnostics.receive({
      'kind': 'login',
      'phase': 'response',
      'status': 200,
      'retcode': 'private-token',
      'act': 'private-account',
      'msg': 'private-phone',
      'password': 'private-password',
      'Cookie': 'private-cookie'
    });
    expect(diagnostics.httpStatus, 200);
    expect(diagnostics.resultCode, isNull);
    expect(diagnostics.action, isNull);
    expect(diagnostics.summary, isNot(contains('private')));
    expect(logs.single, contains('http=200'));
    expect(logs.single, isNot(contains('private')));
    diagnostics.receive({'kind': 'other', 'phase': 'request'});
    diagnostics.receive({'kind': 'login', 'phase': 'unknown'});
    expect(diagnostics.attempts, 0);
    expect(logs, hasLength(1));
  });
}
