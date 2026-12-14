import 'dart:convert';

enum NotificationKind { comments, likes, mentions, followers, direct, groups }

class NotificationIdentity {
  const NotificationIdentity(
      {required this.uid, required this.fingerprint, required this.userAgent});
  final String uid, fingerprint, userAgent;
  Map<String, Object> toJson() =>
      {'uid': uid, 'fingerprint': fingerprint, 'agent': userAgent};
  static NotificationIdentity? fromJson(dynamic value) {
    if (value is! Map ||
        value['uid'] is! String ||
        !RegExp(r'^[1-9]\d*$').hasMatch(value['uid']) ||
        value['fingerprint'] is! String ||
        value['agent'] is! String) return null;
    return NotificationIdentity(
        uid: value['uid'],
        fingerprint: value['fingerprint'],
        userAgent: value['agent']);
  }
}

class NotificationPreferences {
  const NotificationPreferences(
      {required this.epoch,
      required this.idBase,
      this.enabled = false,
      this.wifiOnly = false,
      this.keepAlive = false,
      this.quietHours = true,
      this.kinds = const {...NotificationKind.values},
      this.identity,
      this.foregroundUntil = 0,
      this.language = 'system'});
  final String epoch;
  final String language;
  final int idBase, foregroundUntil;
  final bool enabled, wifiOnly, keepAlive, quietHours;
  final Set<NotificationKind> kinds;
  final NotificationIdentity? identity;
  List<int> get ids =>
      [for (final kind in NotificationKind.values) idBase + kind.index];
  Map<String, dynamic> toJson() => {
        'epoch': epoch,
        'base': idBase,
        'enabled': enabled,
        'wifi': wifiOnly,
        'keepAlive': keepAlive,
        'quietHours': quietHours,
        'kinds': kinds.map((k) => k.name).toList(),
        'identity': identity?.toJson(),
        'foreground': foregroundUntil,
        'language': language
      };
  factory NotificationPreferences.fromJson(Map<String, dynamic> row) =>
      NotificationPreferences(
          epoch: row['epoch'] as String,
          idBase: row['base'] as int,
          enabled: row['enabled'] == true,
          wifiOnly: row['wifi'] == true,
          keepAlive: row['keepAlive'] == true,
          quietHours: row['quietHours'] != false,
          kinds: {
            for (final kind in NotificationKind.values)
              if ((row['kinds'] as List? ?? []).contains(kind.name)) kind
          },
          identity: NotificationIdentity.fromJson(row['identity']),
          foregroundUntil: row['foreground'] as int? ?? 0,
          language: row['language'] as String? ?? 'system');
  NotificationPreferences copy(
          {String? epoch,
          int? idBase,
          bool? enabled,
          bool? wifiOnly,
          bool? keepAlive,
          bool? quietHours,
          Set<NotificationKind>? kinds,
          NotificationIdentity? identity,
          bool clearIdentity = false,
          int? foregroundUntil,
          String? language}) =>
      NotificationPreferences(
          epoch: epoch ?? this.epoch,
          idBase: idBase ?? this.idBase,
          enabled: enabled ?? this.enabled,
          wifiOnly: wifiOnly ?? this.wifiOnly,
          keepAlive: keepAlive ?? this.keepAlive,
          quietHours: quietHours ?? this.quietHours,
          kinds: kinds ?? this.kinds,
          identity: clearIdentity ? null : identity ?? this.identity,
          foregroundUntil: foregroundUntil ?? this.foregroundUntil,
          language: language ?? this.language);
}

class NotificationTap {
  const NotificationTap(this.epoch, this.kind, {this.version = 0});
  final String epoch;
  final NotificationKind kind;
  final int version;
  String encode() =>
      jsonEncode({'epoch': epoch, 'kind': kind.name, 'v': version});
  static NotificationTap? parse(String? value) {
    if (value == null || value.length > 256) return null;
    try {
      final json = jsonDecode(value);
      if (json is! Map ||
          json['v'] is! int ||
          json['v'] < 1 ||
          json['v'] > 2147483647 ||
          json['epoch'] is! String ||
          !RegExp(r'^[a-f0-9]{32}$').hasMatch(json['epoch'])) return null;
      final kind = NotificationKind.values
          .where((k) => k.name == json['kind'])
          .firstOrNull;
      return kind == null
          ? null
          : NotificationTap(json['epoch'], kind, version: json['v']);
    } catch (_) {
      return null;
    }
  }
}

class NotificationNotice extends NotificationTap {
  const NotificationNotice(
      {required String epoch,
      required NotificationKind kind,
      required this.id,
      required this.count,
      required int version})
      : super(epoch, kind, version: version);
  final int id, count;
}

class NotificationLease {
  const NotificationLease(this.token, this.preferences);
  final String token;
  final NotificationPreferences preferences;
}

abstract class NotificationDelivery {
  Future<bool> granted();
  Future<bool> requestPermission();
  Future<bool> sendTestNotification();
  Future<void> show(NotificationNotice notice);
  Future<void> cancel(int id);
}
