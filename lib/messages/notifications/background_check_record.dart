import 'dart:math' as math;

enum BackgroundCheckState {
  running,
  checked,
  skipped,
  failed,
  timedOut,
  cancelled
}

enum BackgroundCheckReason {
  none,
  disabled,
  signedOut,
  noCategories,
  wifiRequired,
  busy,
  foreground,
  sessionChanged,
  sessionExpired,
  noData,
  network,
  unavailable,
  permissionOff,
  deliveryFailed,
  quietHours,
  rateLimited,
}

class BackgroundCheckProgress {
  const BackgroundCheckProgress(
      {this.readSucceeded = false,
      this.persisted = false,
      this.notificationsSubmitted = 0,
      this.notificationFailures = 0});
  final bool readSucceeded, persisted;
  final int notificationsSubmitted, notificationFailures;
  BackgroundCheckProgress merge(BackgroundCheckProgress other) =>
      BackgroundCheckProgress(
          readSucceeded: readSucceeded || other.readSucceeded,
          persisted: persisted || other.persisted,
          notificationsSubmitted: math
              .max(notificationsSubmitted, other.notificationsSubmitted)
              .clamp(0, 6),
          notificationFailures: math
              .max(notificationFailures, other.notificationFailures)
              .clamp(0, 6));
}

/// Automatic reporting schema: no account identity, count by category, raw
/// exception, response text, credential, URL or request payload is accepted.
class BackgroundCheckRecord {
  const BackgroundCheckRecord(
      {required this.id,
      required this.startedAtMs,
      this.finishedAtMs,
      this.state = BackgroundCheckState.running,
      this.reason = BackgroundCheckReason.none,
      this.readSucceeded = false,
      this.persisted = false,
      this.notificationsSubmitted = 0,
      this.notificationFailures = 0,
      this.version = 'unknown',
      this.build = 'unknown'});
  final String id, version, build;
  final int startedAtMs;
  final int? finishedAtMs;
  final BackgroundCheckState state;
  final BackgroundCheckReason reason;
  final bool readSucceeded, persisted;
  final int notificationsSubmitted, notificationFailures;
  static final _id = RegExp(r'^[a-fA-F0-9-]{1,80}$');
  static final _version = RegExp(r'^\d{1,10}(?:\.\d{1,10}){0,3}$');
  static final _build = RegExp(r'^\d{1,12}$');
  static String safeVersion(String value) =>
      _version.hasMatch(value) ? value : 'unknown';
  static String safeBuild(String value) =>
      _build.hasMatch(value) ? value : 'unknown';
  BackgroundCheckProgress get progress => BackgroundCheckProgress(
      readSucceeded: readSucceeded,
      persisted: persisted,
      notificationsSubmitted: notificationsSubmitted,
      notificationFailures: notificationFailures);

  static BackgroundCheckRecord? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'],
        started = raw['startedAtMs'],
        finished = raw['finishedAtMs'];
    final state = BackgroundCheckState.values
        .where((s) => s.name == raw['state'])
        .firstOrNull;
    final reason = BackgroundCheckReason.values
        .where((r) => r.name == raw['reason'])
        .firstOrNull;
    if (id is! String ||
        !_id.hasMatch(id) ||
        started is! int ||
        started < 0 ||
        started > 8640000000000000 ||
        (finished != null &&
            (finished is! int ||
                finished < started ||
                finished > 8640000000000000)) ||
        state == null ||
        reason == null) return null;
    final submitted = raw['notificationsSubmitted'] ?? 0;
    final failures = raw['notificationFailures'] ?? 0;
    if (submitted is! int ||
        submitted < 0 ||
        submitted > 6 ||
        failures is! int ||
        failures < 0 ||
        failures > 6) return null;
    return BackgroundCheckRecord(
        id: id,
        startedAtMs: started,
        finishedAtMs: finished as int?,
        state: state,
        reason: reason,
        readSucceeded: raw['readSucceeded'] == true,
        persisted: raw['persisted'] == true,
        notificationsSubmitted: submitted,
        notificationFailures: failures,
        version: safeVersion(
            raw['version'] is String ? raw['version'] as String : ''),
        build: safeBuild(raw['build'] is String ? raw['build'] as String : ''));
  }

  Map<String, Object> toJson() => {
        'id': id,
        'startedAtMs': startedAtMs,
        if (finishedAtMs != null) 'finishedAtMs': finishedAtMs!,
        'state': state.name,
        'reason': reason.name,
        'readSucceeded': readSucceeded,
        'persisted': persisted,
        'notificationsSubmitted': notificationsSubmitted,
        'notificationFailures': notificationFailures,
        'version': safeVersion(version),
        'build': safeBuild(build),
      };

  Map<String, Object> toReportJson() => Map.unmodifiable({
        if (_id.hasMatch(id)) 'id': id,
        'startedAt':
            DateTime.fromMillisecondsSinceEpoch(startedAtMs, isUtc: true)
                .toIso8601String(),
        if (finishedAtMs != null)
          'finishedAt':
              DateTime.fromMillisecondsSinceEpoch(finishedAtMs!, isUtc: true)
                  .toIso8601String(),
        'state': state.name,
        'reason': reason.name,
        'readSucceeded': readSucceeded,
        'persisted': persisted,
        'notificationsSubmitted': notificationsSubmitted.clamp(0, 6),
        'notificationFailures': notificationFailures.clamp(0, 6),
        'version': safeVersion(version),
        'build': safeBuild(build),
      });
}

class BackgroundCheckHistory {
  const BackgroundCheckHistory(
      {required this.available, this.records = const []});
  final bool available;
  final List<BackgroundCheckRecord> records;
}

/// Epoch is only an internal SQL guard, never part of exported records.
class BackgroundCheckHandle {
  const BackgroundCheckHandle(this.id, this.epoch);
  final String id, epoch;
}
