import '../../feed/feed_data.dart';
import '../../l10n/copy.dart';
import '../../performance/fast_patterns.dart';
import 'webim_transport.dart';

Never webImUnconfirmed() =>
    throw const FeedException(Copy.deliveryCouldNotBeConfirmedRefreshThe);

/// Converts a failure after bytes may have been sent into an unconfirmed
/// delivery while keeping the response classification that callers (such as
/// batch unread clearing) use to stop on rate limits or expired sessions.
FeedException webImUnconfirmedFrom(FeedException error) => FeedException(
      Copy.deliveryCouldNotBeConfirmedRefreshThe,
      needsSession: error.needsSession,
      rateLimited: error.rateLimited,
      kind: error.kind,
      httpStatus: error.httpStatus,
      weiboCode: error.weiboCode,
      endpoint: error.endpoint,
      source: error.source,
      errorType: error.errorType,
    );

bool _isFalsyFlag(Object? value) => value == false || value == 0 || value == '0';

bool _isOverThreeMins(Object? value) {
  if (value is! String) return false;
  return value.contains('三分钟') ||
      value.toLowerCase().contains('over 3 mins');
}

bool _hasPositiveId(Object? value) =>
    value != null && isPositiveNumericId('$value');

// Let the typed message API translate explicit rejections. Connection
// failures and replies without an acknowledgement still stay unconfirmed.
bool webImMessageActionRejected(Map<String, dynamic> json) =>
    (json['error'] != null && json['error'] != '') ||
    json['error_code'] != null ||
    _isFalsyFlag(json['result']) ||
    _isFalsyFlag(json['ok']) ||
    _isOverThreeMins(json['error_msg']) ||
    _isOverThreeMins(json['msg']);

bool webImAcknowledged(String path, Map<String, dynamic> json) {
  if (_isFalsyFlag(json['ok']) || _isFalsyFlag(json['result'])) {
    return false;
  }
  if (path == '/webim/groupchat/create.json') {
    return _hasPositiveId(json['id']);
  }
  if (path == '/webim/groupchat/join.json') {
    final pending = json['need_validate_invite_uids'];
    final values = pending is List
        ? pending
        : pending is String
            ? pending.split(',')
            : const [];
    if (values.isNotEmpty &&
        values.every((id) =>
            (id is String || id is int) && isPositiveNumericId('$id'))) {
      return true;
    }
  }
  if (path == '/webim/2/direct_messages/new.json' ||
      path == '/webim/groupchat/send_message.json') {
    return _hasPositiveId(json['id']) ||
        _hasPositiveId(json['idstr']) ||
        _hasPositiveId(json['mid']);
  }
  if (WebImPaths.unreadWritePaths.contains(path)) {
    return json['result'] == true ||
        json['result'] == 1 ||
        json['result'] == '1' ||
        json['ok'] == 1 ||
        json['ok'] == true ||
        json['code'] == 0 ||
        json['code'] == '0' ||
        (json['result'] == null &&
            json['error'] == null &&
            json['error_code'] == null);
  }
  final result = json['result'];
  return result == true || result == 1 || result == '1';
}
