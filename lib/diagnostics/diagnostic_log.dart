import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import '../performance/fast_patterns.dart';

final _signedNumber = RegExp(r'^-?\d{1,10}$');

final _longHex = RegExp(r'^[0-9a-fA-F]{16,}$');

final _safePath = RegExp(r'^/[a-zA-Z0-9_./!:-]{1,79}$');

final _safeName = RegExp(r'^[A-Za-z_][A-Za-z0-9_]{0,40}$');

enum DiagnosticEvent {
  startup,
  sessionRestore,
  sessionCheck,
  guestCookie,
  login,
  loginWeb,
  feed,
  messages,
  messageSource,
  notificationCheck,
  notificationDelivery,
  notificationPreferences,
  officialSettings,
  chatPhotoUpload,
  chatPhotoSend,
  chatPhotoRead,
  chatDirectory,
  chatGroupWrite,
  chatFileUpload,
  chatFileSend,
  postVisibility,
  postPin,
  videoPlayback,
  http,
}

enum DiagnosticOutcome {
  started,
  succeeded,
  empty,
  failed,
  timedOut,
  invalidResponse,
  rateLimited,
  parseError,
  serverError,
  needsSession,
  guest,
  authenticated,
  unavailable,
  cancelled,
  verificationRequired,
  expired,
}

enum DiagnosticSource { mobile, desktop, search, webim }

enum DiagnosticReason {
  network,
  timeout,
  rateLimited,
  wafChallenge,
  sessionExpired,
  serverError,
  invalidResponse,
  parseError,
  accountChanged,
  cancelled,
  expired,
  playbackError,
  unknown,
}

enum DiagnosticStage {
  request,
  response,
  decode,
  parse,
  fallback,
  init,
  runtime,
  cache,
  refresh,
}

enum DiagnosticTarget {
  coldStart,
  background,
  foreground,
  loginCompleted,
  manualCheck,
  requestRejected,
  recommended,
  hot,
  following,
  latest,
  channels,
  identity,
  container,
  receivedComments,
  followingComments,
  sentComments,
  mentionedPosts,
  followingPosts,
  originalPosts,
  mentionedComments,
  followingMentions,
  pinPost,
  unpinPost,
  likes,
  video,
  liveStream,
  livePhoto,
}

/// Only fixed tags and bounded numbers cross the logging boundary.
class DiagnosticLog {
  DiagnosticLog(
      {this.capacity = 200, DateTime Function()? now, this.echo = false})
      : assert(capacity > 0),
        _now = now ?? DateTime.now;

  static final app = DiagnosticLog(echo: kDebugMode);
  final int capacity;
  final bool echo;
  final DateTime Function() _now;
  static const _retention = Duration(hours: 24);
  static const _maxFileBytes = 256 * 1024;
  final _events = <Map<String, Object>>[];
  int _nextOperation = 0;
  File? _file;
  Timer? _saveTimer;
  Future<void> _writes = Future.value();

  static int? numericCode(Object? value) {
    if (value is String && _signedNumber.hasMatch(value)) {
      value = int.tryParse(value);
    }
    return value is int && value >= -2147483648 && value <= 2147483647
        ? value
        : null;
  }

  /// Strips scheme, host, query, fragment, and numeric/hex ID segments so
  /// diagnostic paths remain safe across exports without leaking UIDs or IDs.
  static String? sanitizePath(String? raw) {
    if (raw == null) return null;
    var value = raw.trim();
    if (value.isEmpty) return null;
    final parsed = Uri.tryParse(value);
    if (parsed != null && (parsed.hasScheme || parsed.host.isNotEmpty)) {
      value = parsed.path;
    } else {
      final q = value.indexOf('?');
      if (q >= 0) value = value.substring(0, q);
      final f = value.indexOf('#');
      if (f >= 0) value = value.substring(0, f);
    }
    if (!value.startsWith('/')) return null;
    final sanitized = value
        .split('/')
        .map((segment) => (segment.length >= 3 && isAsciiDigits(segment)) ||
                _longHex.hasMatch(segment)
            ? ':id'
            : segment)
        .join('/');
    if (sanitized != '/' && !_safePath.hasMatch(sanitized)) {
      return null;
    }
    return sanitized;
  }

  /// Allows only pure Dart runtime type identifiers (no exception messages).
  static String? sanitizeErrorType(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    return _safeName.hasMatch(trimmed) ? trimmed : null;
  }

  DiagnosticSpan begin(
    DiagnosticEvent event, {
    DiagnosticTarget? target,
    DiagnosticSource? source,
    String? path,
  }) {
    final safePath = sanitizePath(path);
    final span = DiagnosticSpan._(
        this, event, target, source, safePath, ++_nextOperation);
    record(event, DiagnosticOutcome.started,
        target: target,
        source: source,
        path: safePath,
        operation: span._operation);
    return span;
  }

  void record(
    DiagnosticEvent event,
    DiagnosticOutcome outcome, {
    DiagnosticTarget? target,
    DiagnosticSource? source,
    String? path,
    DiagnosticReason? reason,
    DiagnosticStage? stage,
    String? errorType,
    int? operation,
    int? elapsedMs,
    int? http,
    int? code,
    int? count,
  }) {
    final safe = _validate({
      'atMs': _now().millisecondsSinceEpoch,
      'event': event.name,
      'outcome': outcome.name,
      'target': target?.name,
      'source': source?.name,
      'path': sanitizePath(path),
      'reason': reason?.name,
      'stage': stage?.name,
      'errorType': sanitizeErrorType(errorType),
      'op': operation,
      'ms': elapsedMs,
      'http': http,
      'code': code,
      'count': count,
    });
    if (safe == null) return;
    _events.add(safe);
    _trim();
    if (echo) debugPrint('[weibo] ${jsonEncode(safe)}');
    _scheduleSave();
  }

  /// Restores cache records through the same schema, including after upgrades.
  Future<void> attach(File file) async {
    final restored = <Map<String, Object>>[];
    try {
      if (await file.exists() && await file.length() <= _maxFileBytes) {
        final saved = jsonDecode(await file.readAsString());
        if (saved is List) {
          for (final event in saved) {
            final validated = _validate(event);
            if (validated != null) restored.add(validated);
          }
        }
      }
    } catch (_) {
      // A stale cache or storage failure cannot affect normal app startup.
    }
    _events.insertAll(0, restored);
    _trim();
    _file = file;
    _scheduleSave();
  }

  /// Import a separate headless engine's bounded, validated log without writing
  /// back to its file. Repeated exports must not duplicate background events.
  Future<void> importFile(File file) async {
    try {
      if (!await file.exists() || await file.length() > _maxFileBytes) return;
      final saved = jsonDecode(await file.readAsString());
      if (saved is! List) return;
      final seen = _events.map(jsonEncode).toSet();
      for (final event in saved) {
        final safe = _validate(event);
        if (safe != null && seen.add(jsonEncode(safe))) _events.add(safe);
      }
      _events.sort((a, b) => (a['atMs'] as int).compareTo(b['atMs'] as int));
      _trim();
      _scheduleSave();
    } catch (_) {/* Background diagnostics never block the UI. */}
  }

  List<Map<String, Object>> snapshot() {
    _trim();
    return List.unmodifiable(_events);
  }

  String formatRecentFailureSnippet({String? tag, int limit = 6}) {
    final failures = snapshot()
        .where((e) =>
            e['outcome'] != DiagnosticOutcome.started.name &&
            e['outcome'] != DiagnosticOutcome.succeeded.name)
        .toList();
    final recent = failures.length <= limit
        ? failures
        : failures.sublist(failures.length - limit);
    final lines = <String>[
      if (tag != null && tag.trim().isNotEmpty) tag.trim(),
      for (final entry in recent)
        jsonEncode({
          'at': DateTime.fromMillisecondsSinceEpoch(entry['atMs'] as int,
                  isUtc: true)
              .toIso8601String(),
          for (final field in entry.entries)
            if (field.key != 'atMs') field.key: field.value,
        }),
    ];
    return lines.join('\n');
  }

  void _trim() {
    final cutoff = _now().subtract(_retention).millisecondsSinceEpoch;
    _events.removeWhere((entry) => (entry['atMs'] as int) < cutoff);
    if (_events.length > capacity) {
      _events.removeRange(0, _events.length - capacity);
    }
  }

  Map<String, Object>? _validate(Object? value) {
    if (value is! Map) return null;
    final now = _now();
    final atMs = value['atMs'];
    final event = value['event'];
    final outcome = value['outcome'];
    if (atMs is! int ||
        atMs < now.subtract(_retention).millisecondsSinceEpoch ||
        atMs > now.millisecondsSinceEpoch ||
        event is! String ||
        !DiagnosticEvent.values.any((tag) => tag.name == event) ||
        outcome is! String ||
        !DiagnosticOutcome.values.any((tag) => tag.name == outcome)) {
      return null;
    }
    final safe = <String, Object>{
      'atMs': atMs,
      'event': event,
      'outcome': outcome
    };
    final target = value['target'];
    if (target is String &&
        DiagnosticTarget.values.any((tag) => tag.name == target)) {
      safe['target'] = target;
    }
    final source = value['source'];
    if (source is String &&
        DiagnosticSource.values.any((tag) => tag.name == source)) {
      safe['source'] = source;
    }
    final path = value['path'];
    if (path is String) {
      final safePath = sanitizePath(path);
      if (safePath != null) safe['path'] = safePath;
    }
    final reason = value['reason'];
    if (reason is String &&
        DiagnosticReason.values.any((tag) => tag.name == reason)) {
      safe['reason'] = reason;
    }
    final stage = value['stage'];
    if (stage is String &&
        DiagnosticStage.values.any((tag) => tag.name == stage)) {
      safe['stage'] = stage;
    }
    final errorType = value['errorType'];
    if (errorType is String) {
      final safeType = sanitizeErrorType(errorType);
      if (safeType != null) safe['errorType'] = safeType;
    }
    for (final key in ['op', 'ms', 'count']) {
      final number = value[key];
      if (number is int && number >= 0 && number <= 2147483647) {
        safe[key] = number;
      }
    }
    final http = value['http'];
    if (http is int && http >= 100 && http <= 599) safe['http'] = http;
    final code = value['code'];
    if (code is int && numericCode(code) != null) safe['code'] = code;
    return Map.unmodifiable(safe);
  }

  void _scheduleSave() {
    if (_file != null)
      _saveTimer ??= Timer(const Duration(milliseconds: 400), flush);
  }

  Future<void> flush() {
    _saveTimer?.cancel();
    _saveTimer = null;
    final file = _file;
    if (file == null) return Future.value();
    return _writes = _writes.then((_) async {
      try {
        await file.parent.create(recursive: true);
        final temp = File('${file.path}.tmp');
        await temp.writeAsString(jsonEncode(snapshot()));
        await temp.rename(file.path);
      } catch (_) {
        // Diagnostics are best effort; never interrupt the user's action.
      }
    });
  }
}

class DiagnosticSpan {
  DiagnosticSpan._(this._log, this._event, this._target, this._source,
      this._path, this._operation);

  final DiagnosticLog _log;
  final DiagnosticEvent _event;
  final DiagnosticTarget? _target;
  final DiagnosticSource? _source;
  final String? _path;
  final int _operation;
  final _elapsed = Stopwatch()..start();
  bool _finished = false;

  void finish(
    DiagnosticOutcome outcome, {
    DiagnosticTarget? target,
    DiagnosticSource? source,
    String? path,
    DiagnosticReason? reason,
    DiagnosticStage? stage,
    String? errorType,
    int? http,
    int? code,
    int? count,
  }) {
    if (_finished) return;
    _finished = true;
    _elapsed.stop();
    _log.record(_event, outcome,
        target: target ?? _target,
        source: source ?? _source,
        path: path ?? _path,
        reason: reason,
        stage: stage,
        errorType: errorType,
        operation: _operation,
        elapsedMs: _elapsed.elapsedMilliseconds,
        http: http,
        code: code,
        count: count);
  }
}
