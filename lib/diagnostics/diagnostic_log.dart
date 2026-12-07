import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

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
  http,
}

enum DiagnosticOutcome {
  started,
  succeeded,
  empty,
  failed,
  timedOut,
  invalidResponse,
  needsSession,
  guest,
  authenticated,
  unavailable,
  cancelled,
  verificationRequired,
  expired,
}

enum DiagnosticSource { mobile, desktop }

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
    if (value is String && RegExp(r'^-?\d{1,10}$').hasMatch(value)) {
      value = int.tryParse(value);
    }
    return value is int && value >= -2147483648 && value <= 2147483647
        ? value
        : null;
  }

  DiagnosticSpan begin(
    DiagnosticEvent event, {
    DiagnosticTarget? target,
    DiagnosticSource? source,
  }) {
    final span =
        DiagnosticSpan._(this, event, target, source, ++_nextOperation);
    record(event, DiagnosticOutcome.started,
        target: target, source: source, operation: span._operation);
    return span;
  }

  void record(
    DiagnosticEvent event,
    DiagnosticOutcome outcome, {
    DiagnosticTarget? target,
    DiagnosticSource? source,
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
  DiagnosticSpan._(
      this._log, this._event, this._target, this._source, this._operation);

  final DiagnosticLog _log;
  final DiagnosticEvent _event;
  final DiagnosticTarget? _target;
  final DiagnosticSource? _source;
  final int _operation;
  final _elapsed = Stopwatch()..start();
  bool _finished = false;

  void finish(
    DiagnosticOutcome outcome, {
    DiagnosticTarget? target,
    DiagnosticSource? source,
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
        operation: _operation,
        elapsedMs: _elapsed.elapsedMilliseconds,
        http: http,
        code: code,
        count: count);
  }
}
