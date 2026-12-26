import 'package:flutter/foundation.dart';

import '../diagnostics/diagnostic_log.dart';

final _resultCodePattern = RegExp(r'^-?\d{1,10}$');

enum DiagnosticMode { off, on, unconfirmed }

class LoginDiagnosticSwitch extends ChangeNotifier {
  LoginDiagnosticSwitch({required this.install, required this.remove});
  final Future<void> Function() install;
  final Future<void> Function() remove;
  DiagnosticMode mode = DiagnosticMode.off;
  bool changing = false;
  bool _disposed = false;

  Future<bool> setEnabled(bool enabled) async {
    if (changing || _disposed) return false;
    changing = true;
    notifyListeners();
    var success = false;
    try {
      if (enabled) {
        await install();
        mode = DiagnosticMode.on;
      } else {
        await remove();
        mode = DiagnosticMode.off;
      }
      success = true;
    } catch (_) {
      if (enabled) {
        try {
          await remove();
          mode = DiagnosticMode.off;
        } catch (_) {
          mode = DiagnosticMode.unconfirmed;
        }
      } else {
        mode = DiagnosticMode.unconfirmed;
      }
    } finally {
      changing = false;
      if (!_disposed) notifyListeners();
    }
    return success;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class LoginDiagnostics extends ChangeNotifier {
  LoginDiagnostics({this.onEvent, this.log, this.source});
  final DiagnosticLog? log;
  final DiagnosticSource? source;
  final void Function(String)? onEvent;
  int attempts = 0;
  int? httpStatus;
  String? resultCode;
  String? action;
  String summary = '尚未捕获登录请求。';
  void receive(Object? message) {
    if (message is! Map) return;
    final kind = message['kind'];
    final phase = message['phase'];
    if (!['login', 'config'].contains(kind) ||
        !['request', 'response', 'network_error'].contains(phase)) return;
    if (phase == 'request') {
      if (kind == 'login') attempts++;
      httpStatus = null;
      resultCode = null;
      action = null;
      summary = kind == 'login' ? '登录请求已发出，等待微博响应。' : '正在读取微博登录配置。';
    } else {
      final status = message['status'];
      httpStatus =
          status is int && status >= 0 && status <= 599 ? status : null;
      final code = message['retcode'];
      final text = code is int || code is String ? '$code' : '';
      resultCode = _resultCodePattern.hasMatch(text) ? text : null;
      action = ['mfa_1', 'mfa_2', 'goto'].contains(message['act'])
          ? message['act'] as String
          : null;
      if (phase == 'network_error' || httpStatus == 0) {
        resultCode = null;
        action = null;
        summary = '请求未收到有效响应，可能已被中断或网络连接失败。';
      } else if (kind == 'config') {
        summary = resultCode == '20000000' ? '微博登录配置已返回。' : '微博登录配置未确认成功。';
      } else if (action == 'mfa_1' || action == 'mfa_2') {
        summary = '微博要求进一步验证，登录尚未完成。';
      } else if ((resultCode == '200000' || resultCode == '20000000') &&
          action == 'goto') {
        summary = '登录接口已返回跳转指令，等待网页返回微博并验证登录状态。';
      } else {
        summary = '微博登录接口未完成登录，请结合数值错误码继续排查。';
      }
    }
    log?.record(
      DiagnosticEvent.loginWeb,
      switch (phase) {
        'request' => DiagnosticOutcome.started,
        'network_error' => DiagnosticOutcome.failed,
        _ when action == 'mfa_1' || action == 'mfa_2' =>
          DiagnosticOutcome.verificationRequired,
        _
            when (kind == 'config' && resultCode == '20000000') ||
                (kind == 'login' &&
                    (resultCode == '200000' || resultCode == '20000000') &&
                    action == 'goto') =>
          DiagnosticOutcome.succeeded,
        _ => DiagnosticOutcome.failed,
      },
      target: kind == 'config' ? DiagnosticTarget.identity : null,
      source: source,
      http: httpStatus,
      code: DiagnosticLog.numericCode(resultCode),
    );
    onEvent?.call('[WeiboLogin] kind=$kind phase=$phase attempt=$attempts '
        'http=${httpStatus ?? "-"} retcode=${resultCode ?? "-"} '
        'act=${action ?? "-"}');
    notifyListeners();
  }
}
