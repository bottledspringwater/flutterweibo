import 'dart:convert';

import '../../performance/fast_patterns.dart';

enum MutedChatBadgeStyle { mutedGray, hidden }

enum NotificationKind { comments, likes, mentions, followers, direct, groups }

typedef BackupNotificationPreferences = ({
  bool enabled,
  bool inAppBadges,
  MutedChatBadgeStyle mutedChatBadge,
  Set<NotificationKind> kinds,
  bool wifiOnly,
  bool keepAlive,
  bool hideDetails,
  bool quietHours,
});

class NotificationIdentity {
  const NotificationIdentity(
      {required this.uid, required this.fingerprint, required this.userAgent});
  final String uid, fingerprint, userAgent;
  Map<String, Object> toJson() =>
      {'uid': uid, 'fingerprint': fingerprint, 'agent': userAgent};
  static NotificationIdentity? fromJson(dynamic value) {
    if (value is! Map ||
        value['uid'] is! String ||
        !isPositiveNumericId(value['uid'] as String) ||
        value['fingerprint'] is! String ||
        value['agent'] is! String) return null;
    return NotificationIdentity(
        uid: value['uid'],
        fingerprint: value['fingerprint'],
        userAgent: value['agent']);
  }
}

class NotificationInboxBaseline {
  const NotificationInboxBaseline(
      {this.directCounter,
      this.groupsCounter,
      this.lastRawDirect,
      this.lastRawGroups,
      this.mutedSignature,
      this.clock,
      this.lastInboxReadAtMs = 0});
  final String? mutedSignature;
  // Use the same time source that stamped the persisted poll.
  final DateTime Function()? clock;
  static String signatureForMutedKeys(Set<String> keys) =>
      keys.isEmpty ? '' : (keys.toList()..sort()).join(',');
  final int? directCounter, groupsCounter, lastRawDirect, lastRawGroups;
  final int lastInboxReadAtMs;
}

class NotificationPreferences {
  const NotificationPreferences(
      {required this.epoch,
      required this.idBase,
      this.enabled = false,
      this.inAppBadges = true,
      this.mutedChatBadge = MutedChatBadgeStyle.mutedGray,
      this.wifiOnly = false,
      this.keepAlive = false,
      this.hideDetails = false,
      this.quietHours = true,
      this.kinds = const {...NotificationKind.values},
      this.identity,
      this.foregroundUntil = 0,
      this.lastInboxReadAtMs = 0,
      this.lastRawDirect,
      this.lastRawGroups,
      this.lastMutedSignature,
      this.language = 'system'});
  final String epoch;
  final String language;
  final String? lastMutedSignature;
  final int idBase, foregroundUntil, lastInboxReadAtMs;
  final int? lastRawDirect, lastRawGroups;
  final bool inAppBadges;
  final MutedChatBadgeStyle mutedChatBadge;
  bool showsInAppBadge(NotificationKind kind) =>
      inAppBadges && kinds.contains(kind);
  bool get hasAnyInAppBadge => inAppBadges && kinds.isNotEmpty;
  bool get hasActiveCategories => inAppBadges || enabled;
  Set<NotificationKind> get chatKinds => {
        if (hasActiveCategories)
          ...kinds.where((k) =>
              k == NotificationKind.direct || k == NotificationKind.groups),
      };
  final bool enabled, wifiOnly, keepAlive, quietHours, hideDetails;
  final Set<NotificationKind> kinds;
  final NotificationIdentity? identity;
  List<int> get ids =>
      [for (final kind in NotificationKind.values) idBase + kind.index];
  static const int schemaVersion = 2;
  Map<String, dynamic> toJson() => {
        'v': schemaVersion,
        'epoch': epoch,
        'base': idBase,
        'enabled': enabled,
        'inAppBadges': inAppBadges,
        'mutedChatBadge': mutedChatBadge.name,
        'wifi': wifiOnly,
        'keepAlive': keepAlive,
        'hideDetails': hideDetails,
        'quietHours': quietHours,
        'kinds': kinds.map((k) => k.name).toList(),
        'identity': identity?.toJson(),
        'foreground': foregroundUntil,
        if (lastInboxReadAtMs > 0) 'inboxAtMs': lastInboxReadAtMs,
        if (lastRawDirect != null) 'rawDirect': lastRawDirect,
        if (lastRawGroups != null) 'rawGroups': lastRawGroups,
        if (lastMutedSignature != null) 'mutedSig': lastMutedSignature,
        'language': language
      };
  factory NotificationPreferences.fromJson(Map<String, dynamic> row) {
    int? whole(Object? v) => v is int
        ? v
        : v is num && v.isFinite && v == v.truncate()
            ? v.toInt()
            : v is String
                ? int.tryParse(v)
                : null;
    int? nonNegative(Object? v) {
      final n = whole(v);
      return n == null || n < 0 ? null : n;
    }

    final epoch = row['epoch'];
    final base = whole(row['base']);
    if (epoch is! String || epoch.isEmpty || base == null) {
      throw const FormatException('Invalid notification preferences');
    }
    final rawKinds = row['kinds'];
    return NotificationPreferences(
        epoch: epoch,
        idBase: base,
        enabled: row['enabled'] == true,
        inAppBadges: row['inAppBadges'] != false,
        mutedChatBadge: row['mutedChatBadge'] == 'hidden'
            ? MutedChatBadgeStyle.hidden
            : MutedChatBadgeStyle.mutedGray,
        wifiOnly: row['wifi'] == true,
        hideDetails: row['hideDetails'] == true,
        keepAlive: row['keepAlive'] == true,
        quietHours: row['quietHours'] != false,
        kinds: {
          for (final kind in NotificationKind.values)
            if (rawKinds is List && rawKinds.contains(kind.name)) kind
        },
        identity: NotificationIdentity.fromJson(row['identity']),
        foregroundUntil: nonNegative(row['foreground']) ?? 0,
        lastInboxReadAtMs: nonNegative(row['inboxAtMs']) ?? 0,
        lastRawDirect: nonNegative(row['rawDirect']),
        lastRawGroups: nonNegative(row['rawGroups']),
        lastMutedSignature:
            row['mutedSig'] is String ? row['mutedSig'] as String : null,
        language: row['language'] is String ? row['language'] as String : 'system');
  }
  NotificationPreferences copy(
          {String? epoch,
          int? idBase,
          bool? enabled,
          bool? inAppBadges,
          MutedChatBadgeStyle? mutedChatBadge,
          bool? wifiOnly,
          bool? keepAlive,
          bool? hideDetails,
          bool? quietHours,
          Set<NotificationKind>? kinds,
          NotificationIdentity? identity,
          bool clearIdentity = false,
          int? foregroundUntil,
          int? lastInboxReadAtMs,
          int? lastRawDirect,
          int? lastRawGroups,
          String? lastMutedSignature,
          bool clearMutedSignature = false,
          bool clearInboxPoll = false,
          String? language}) =>
      NotificationPreferences(
          epoch: epoch ?? this.epoch,
          idBase: idBase ?? this.idBase,
          enabled: enabled ?? this.enabled,
          inAppBadges: inAppBadges ?? this.inAppBadges,
          mutedChatBadge: mutedChatBadge ?? this.mutedChatBadge,
          wifiOnly: wifiOnly ?? this.wifiOnly,
          hideDetails: hideDetails ?? this.hideDetails,
          keepAlive: keepAlive ?? this.keepAlive,
          quietHours: quietHours ?? this.quietHours,
          kinds: kinds ?? this.kinds,
          identity: clearIdentity ? null : identity ?? this.identity,
          foregroundUntil: foregroundUntil ?? this.foregroundUntil,
          lastInboxReadAtMs:
              clearInboxPoll ? 0 : lastInboxReadAtMs ?? this.lastInboxReadAtMs,
          lastRawDirect:
              clearInboxPoll ? null : lastRawDirect ?? this.lastRawDirect,
          lastRawGroups:
              clearInboxPoll ? null : lastRawGroups ?? this.lastRawGroups,
          lastMutedSignature: clearInboxPoll || clearMutedSignature
              ? null
              : lastMutedSignature ?? this.lastMutedSignature,
          language: language ?? this.language);
}

class NotificationTap {
  const NotificationTap(this.epoch, this.kind,
      {this.version = 0, this.chatId, this.isRequest = false, this.titleText});
  final String? chatId, titleText;
  final bool isRequest;
  final String epoch;
  final NotificationKind kind;
  final int version;
  static final _epochPattern = RegExp(r'^[a-f0-9]{32}$');
  String encode() => jsonEncode({
        'epoch': epoch,
        'kind': kind.name,
        'v': version,
        if (chatId != null) 'chatId': chatId,
        if (isRequest) 'req': true,
        if (titleText != null)
          'title': String.fromCharCodes(titleText!.runes.take(40)),
      });
  static NotificationTap? parse(String? value) {
    if (value == null || value.length > 1024) return null;
    try {
      final json = jsonDecode(value);
      if (json is! Map ||
          json['v'] is! int ||
          json['v'] < 1 ||
          json['v'] > 2147483647 ||
          json['epoch'] is! String ||
          !_epochPattern.hasMatch(json['epoch'] as String)) return null;
      final kind = NotificationKind.values
          .where((k) => k.name == json['kind'])
          .firstOrNull;
      final id = json['chatId'], title = json['title'], req = json['req'];
      if (kind == null ||
          (id != null &&
              (id is! String ||
                  !isPositiveNumericId(id) ||
                  (kind != NotificationKind.direct &&
                      kind != NotificationKind.groups))) ||
          (req != null && req is! bool) ||
          (req == true && id == null) ||
          (title != null && title is! String)) return null;
      return NotificationTap(json['epoch'], kind,
          version: json['v'],
          chatId: id,
          isRequest: req == true,
          titleText: title);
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
      required int version,
      String? chatId,
      bool isRequest = false,
      this.senderTitle,
      this.messagePreview})
      : super(epoch, kind,
            version: version,
            chatId: chatId,
            isRequest: isRequest,
            titleText: senderTitle);
  final String? senderTitle, messagePreview;
  final int id, count;
}

class NotificationLease {
  const NotificationLease(this.token, this.preferences);
  final String token;
  final NotificationPreferences preferences;
}

typedef NotificationSnippetLoader = Future<({String title, String body})?>
    Function(NotificationIdentity, NotificationKind);

abstract interface class NotificationSnippetSource {
  NotificationSnippetLoader? get loadSnippet;
}

abstract class NotificationDelivery {
  Future<bool> granted();
  Future<bool> requestPermission();
  Future<bool> sendTestNotification();
  Future<void> show(NotificationNotice notice);
  Future<void> cancel(int id);
}
