import '../../feed/feed_data.dart';
import '../../l10n/copy.dart';
import 'notification_types.dart';

enum WeiboReminderMode { unknown, dot, following, number }

/// Values observed in the official desktop message settings page. Unknown
/// fields survive caching, but never become switches or inferred permissions.
class WeiboNotificationPreferences {
  WeiboNotificationPreferences.fromJson(Map<String, dynamic> json)
      : _raw = Map.unmodifiable(json);
  final Map<String, dynamic> _raw;
  Map<String, dynamic> toJson() => Map.of(_raw);
  int? value(String key) {
    final raw = _raw[key];
    return raw is int
        ? raw
        : raw is String
            ? int.tryParse(raw)
            : null;
  }

  WeiboReminderMode _audience(String key) => switch (value(key)) {
        1 => WeiboReminderMode.dot,
        2 => WeiboReminderMode.following,
        3 => WeiboReminderMode.number,
        _ => WeiboReminderMode.unknown,
      };
  WeiboReminderMode _display(String key) => switch (value(key)) {
        1 => WeiboReminderMode.dot,
        2 => WeiboReminderMode.number,
        _ => WeiboReminderMode.unknown,
      };
  WeiboReminderMode get mentions => _audience('at_me');
  WeiboReminderMode get comments => _audience('comment');
  WeiboReminderMode get likes => _display('in_like');
  WeiboReminderMode get groups => _display('chat_group_notify');
  bool get hasFollowingMode =>
      mentions == WeiboReminderMode.following ||
      comments == WeiboReminderMode.following;
  WeiboReminderMode mode(NotificationKind kind) => switch (kind) {
        NotificationKind.mentions => mentions,
        NotificationKind.comments => comments,
        NotificationKind.likes => likes,
        NotificationKind.groups => groups,
        _ => WeiboReminderMode.unknown,
      };

  // The mobile unread endpoint has no verified followed/non-followed split.
  // Only a confirmed all-numeric mode may display its aggregate count.
  int? badgeCount(NotificationKind kind, int? unread) =>
      unread != null && unread > 0 && mode(kind) == WeiboReminderMode.number
          ? unread
          : null;
}

class WeiboNotificationPreferencesApi {
  const WeiboNotificationPreferencesApi(this.getJson);
  final Future<Map<String, dynamic>> Function(Uri) getJson;
  Future<WeiboNotificationPreferences> fetch(String uid) async {
    final identity = await getJson(
        Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'}));
    requireSuccess(identity);
    if ('${identity['data']}' != uid) {
      throw const FeedException(Copy.yourDesktopLoginBelongsToADifferent);
    }
    final json =
        await getJson(Uri.https('weibo.com', '/ajax/setting/getSettings'));
    requireSuccess(json);
    final settings = json['settings'];
    if (settings is! Map || settings.isEmpty) {
      throw const FormatException('Missing notification preferences');
    }
    return WeiboNotificationPreferences.fromJson(
        Map<String, dynamic>.from(settings));
  }
}
