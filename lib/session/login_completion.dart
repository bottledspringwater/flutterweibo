import 'package:flutter/foundation.dart';

enum LoginCompletionStatus {
  waiting,
  checking,
  saving,
  verificationFailed,
  saveFailed,
  completed,
}

/// Verifying identity and persisting cookies must both succeed before returning.
/// Navigation invalidates outstanding work; page events share one check at a time.
class LoginCompletion extends ChangeNotifier {
  LoginCompletion(
      {required this.verify,
      required this.save,
      required this.onCompleted,
      this.canComplete = _alwaysActive});
  final Future<bool> Function() verify;
  final Future<bool> Function() save;
  final VoidCallback onCompleted;
  final bool Function() canComplete;
  static bool _alwaysActive() => true;
  LoginCompletionStatus status = LoginCompletionStatus.waiting;
  bool _running = false;
  bool _disposed = false;
  bool _completed = false;
  int _epoch = 0;

  Future<void> check() async {
    if (_running || _disposed || _completed || !canComplete()) return;
    final epoch = _epoch;
    bool current() => !_disposed && epoch == _epoch;
    _running = true;
    status = LoginCompletionStatus.checking;
    notifyListeners();
    try {
      final authenticated = await verify();
      if (!current()) return;
      if (!authenticated || !canComplete()) {
        status = LoginCompletionStatus.waiting;
        return;
      }
      status = LoginCompletionStatus.saving;
      notifyListeners();
      try {
        final saved = await save();
        if (!current()) return;
        if (!saved) {
          status = LoginCompletionStatus.saveFailed;
          return;
        }
      } catch (_) {
        if (current()) status = LoginCompletionStatus.saveFailed;
        return;
      }
      if (!canComplete()) {
        status = LoginCompletionStatus.waiting;
        return;
      }
      _completed = true;
      status = LoginCompletionStatus.completed;
      onCompleted();
    } catch (_) {
      if (current()) status = LoginCompletionStatus.verificationFailed;
    } finally {
      _running = false;
      if (!_disposed) notifyListeners();
    }
  }

  void invalidate() {
    if (_disposed || _completed) return;
    _epoch++;
    status = LoginCompletionStatus.waiting;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _epoch++;
    super.dispose();
  }
}
