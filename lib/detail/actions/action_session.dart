import '../../feed/feed_data.dart';
import '../../l10n/copy.dart';
import 'action_transport.dart';

class ServerRejectedWrite implements Exception {
  const ServerRejectedWrite(this.error);
  final FeedException error;
}

/// All writes through one API instance share this lock and account guard.
class ActionSession {
  ActionSession(this.transport);
  final ActionTransport transport;
  bool sending = false;

  FeedException writeFailure(Map<String, dynamic> result) {
    final message = plainText('${result['msg'] ?? result['message'] ?? ''}');
    return FeedException(
        message.isEmpty ? Copy.actionFailedCheckYourLoginOrComplete : message,
        needsSession: result['ok'] == -100);
  }

  String checkedText(String value) {
    if (value.trim().isEmpty)
      throw const FeedException(Copy.writeACommentFirst);
    return value.trim();
  }

  Future<void> runPostingSession(
    Future<void> Function(String, String, void Function({bool submitted}))
        action, {
    String? expectedUid,
  }) async {
    if (sending)
      throw const FeedException(Copy.pleaseWaitForThePreviousActionTo);
    sending = true;
    final before = transport.generation?.call();
    void ensureCurrent({bool submitted = false}) {
      if (before != transport.generation?.call()) {
        throw FeedException(submitted
            ? Copy.yourLoginHasChangedRefreshToCheck
            : Copy.yourLoginHasChangedTryAgain);
      }
    }

    try {
      final config =
          await transport.getJson(Uri.https('m.weibo.cn', '/api/config'));
      requireSuccess(config);
      final data = asMap(config['data']);
      final token = data['st'];
      if (weiboFlag(data['login']) != true ||
          token is! String ||
          token.isEmpty) {
        throw const FeedException(Copy.logInToContinue, needsSession: true);
      }
      final uid = '${data['uid'] ?? ''}';
      if (expectedUid != null && uid != expectedUid) {
        throw const FeedException(Copy.yourLoginHasChangedReopenTheComposer);
      }
      ensureCurrent();
      await action(token, uid, ensureCurrent);
    } finally {
      sending = false;
    }
  }

  Future<void> submit(String path, Map<String, String> fields, String token,
      void Function({bool submitted}) ensureCurrent) async {
    ensureCurrent();
    final result = await transport
        .postForm(Uri.https('m.weibo.cn', path), {...fields, 'st': token});
    ensureCurrent(submitted: true);
    if (const {'/api/chat/send', '/api/groupchat/send'}.contains(path) &&
        !const {1, 0, true, false, -100, '-100'}.contains(result['ok'])) {
      throw const FeedException(Copy.deliveryCouldNotBeConfirmedRefreshThe);
    }
    if (result['ok'] != 1 && result['ok'] != true) {
      final failure = writeFailure(result);
      if (path == '/comments/destroy' && !failure.needsSession) {
        throw ServerRejectedWrite(failure);
      }
      throw failure;
    }
  }
}
