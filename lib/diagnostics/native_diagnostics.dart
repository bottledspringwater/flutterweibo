import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

final _dartLocation = RegExp(
    r'\((package:flutterweibo/[A-Za-z0-9_./-]+\.dart|dart:[A-Za-z0-9_./-]+):(\d+):(\d+)\)');

final diagnosticOsVersionPattern =
    RegExp(r'^(?:Version |Android )?(\d+(?:\.\d+){0,3})(?:\s|$)');

final diagnosticVersionPattern = RegExp(r'^\d{1,10}(?:\.\d{1,10}){0,3}$');

final diagnosticBuildPattern = RegExp(r'^\d{1,12}$');

/// A separate, longer-lived archive. Business events keep their existing ring.
/// Unknown fields and raw error descriptions never cross this boundary.
class NativeDiagnosticArchive {
  NativeDiagnosticArchive({DateTime Function()? now})
      : _now = now ?? DateTime.now;

  static const maxBytes = 128 * 1024;
  static const capacity = 32;
  static const retention = Duration(days: 30);
  final DateTime Function() _now;
  final _events = <Map<String, Object>>[];
  File? _file;
  Future<void>? _writing;
  bool _dirty = false;

  static final _id = RegExp(r'^[a-fA-F0-9-]{1,80}$');
  static final _frame = RegExp(
      r'^(?:java:[A-Za-z_$][A-Za-z0-9_.$<>]{0,180}:-?\d{1,10}|image:[a-fA-F0-9]{8}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{12}:\d{1,20}|dart:(?:package:flutterweibo/[A-Za-z0-9_./-]+\.dart|dart:[A-Za-z0-9_./-]+):\d{1,10}:\d{1,10})$');

  Map<String, Object>? _validate(Object? raw) {
    if (raw is! Map) return null;
    final at = raw['atMs'];
    final id = raw['id'];
    final now = _now().millisecondsSinceEpoch;
    if (at is! int ||
        at > now ||
        at < now - retention.inMilliseconds ||
        id is! String ||
        !_id.hasMatch(id)) return null;
    final requiredTags = <String, Set<String>>{
      'kind': {
        'crash',
        'anr',
        'mainThreadStall',
        'dartStall',
        'flutterError',
        'dartError'
      },
      'platform': {'android', 'ios', 'dart'},
      'source': {
        'androidExit',
        'androidUncaught',
        'watchdog',
        'metricKit',
        'flutter'
      },
      'evidence': {'system', 'uncaught', 'suspected'},
    };
    final safe = <String, Object>{'id': id, 'atMs': at};
    for (final entry in requiredTags.entries) {
      if (!entry.value.contains(raw[entry.key])) return null;
      safe[entry.key] = raw[entry.key] as String;
    }
    // A watchdog must never be presented as OS-confirmed crash/ANR evidence.
    if (safe['source'] == 'watchdog' &&
        (safe['evidence'] != 'suspected' ||
            !{'mainThreadStall', 'dartStall'}.contains(safe['kind'])))
      return null;
    for (final field in ['version', 'osVersion']) {
      final value = raw[field];
      safe[field] = value is String && diagnosticVersionPattern.hasMatch(value)
          ? value
          : 'unknown';
    }
    final build = raw['build'];
    safe['build'] = build is String && diagnosticBuildPattern.hasMatch(build)
        ? build
        : 'unknown';
    for (final entry in <String, Set<String>>{
      'buildMode': {'debug', 'profile', 'release', 'unknown'},
      'versionSource': {'process', 'diagnostic', 'unknown'},
      'timeBasis': {'exact', 'windowEnd'},
    }.entries) {
      final value = raw[entry.key];
      if (entry.value.contains(value)) safe[entry.key] = value as String;
    }
    final duration = raw['durationMs'];
    if (duration is int && duration >= 0 && duration <= 86400000) {
      safe['durationMs'] = duration;
    }
    final start = raw['windowStartMs'];
    if (start is int && start >= 0 && start <= at)
      safe['windowStartMs'] = start;
    for (final key in ['reason', 'signal', 'exceptionCode']) {
      final value = raw[key];
      if (value is int && value.abs() <= 9007199254740991) safe[key] = value;
    }
    final frames = raw['frames'];
    if (frames is List) {
      safe['frames'] = List<String>.unmodifiable(frames
          .take(64)
          .whereType<String>()
          .where((s) => s.length <= 220 && _frame.hasMatch(s))
          .take(16));
    }
    return Map<String, Object>.unmodifiable(safe);
  }

  void merge(Iterable<Object?> events) {
    final seen = _events.map(_key).toSet();
    for (final raw in events.take(64)) {
      final safe = _validate(raw);
      if (safe != null && seen.add(_key(safe))) _events.add(safe);
    }
    _trim();
  }

  String _key(Map<String, Object> value) =>
      '${value['platform']}/${value['source']}/${value['id']}';

  void _trim() {
    final now = _now().millisecondsSinceEpoch;
    _events.removeWhere((e) =>
        (e['atMs'] as int) < now - retention.inMilliseconds ||
        (e['atMs'] as int) > now);
    _events.sort((a, b) => (a['atMs'] as int).compareTo(b['atMs'] as int));
    if (_events.length > capacity)
      _events.removeRange(0, _events.length - capacity);
    while (_events.isNotEmpty &&
        utf8.encode(jsonEncode(_events)).length > maxBytes) {
      _events.removeAt(0);
    }
  }

  List<Map<String, Object>> snapshot() {
    _trim();
    return List.unmodifiable(_events);
  }

  Future<void> attach(File file) async {
    try {
      if (await file.exists() && await file.length() <= maxBytes) {
        final raw = jsonDecode(await file.readAsString());
        if (raw is List) merge(raw);
      }
    } catch (_) {/* Corrupt caches cannot block startup. */}
    _file = file;
    await flush();
  }

  Future<void> flush() {
    if (_file == null) return Future.value();
    _dirty = true;
    if (_writing case final pending?) return pending;
    final done = Completer<void>();
    _writing = done.future;
    unawaited(_drainWrites(done));
    return done.future;
  }

  Future<void> _drainWrites(Completer<void> done) async {
    // One active write and one dirty flag, even during an error storm. All
    // callers await the same drain, which includes their latest snapshot.
    while (_dirty) {
      _dirty = false;
      final file = _file;
      if (file == null) break;
      try {
        await file.parent.create(recursive: true);
        final temporary = File('${file.path}.tmp');
        await temporary.writeAsString(jsonEncode(snapshot()), flush: true);
        await temporary.rename(file.path);
      } catch (_) {/* Best effort; error capture must never throw. */}
    }
    // No await between the final dirty check and completion: a late caller
    // starts a new drain instead of losing its request to a finished future.
    _writing = null;
    done.complete();
  }
}

typedef NativeDiagnosticInvoke = Future<Object?> Function(String method);

class NativeDiagnostics {
  NativeDiagnostics(
      {NativeDiagnosticArchive? archive,
      NativeDiagnosticInvoke? invoke,
      this.timeout = const Duration(seconds: 2)})
      : archive = archive ?? NativeDiagnosticArchive(),
        _invoke = invoke ?? _channel.invokeMethod<Object?>;

  static const _channel = MethodChannel('weibo/native_diagnostics');
  static final app = NativeDiagnostics();
  final NativeDiagnosticArchive archive;
  final NativeDiagnosticInvoke _invoke;
  final Duration timeout;
  List<String> capabilities = const [];
  String collectionStatus = 'unavailable';
  Future<void>? _collecting;

  Future<void> collect() =>
      _collecting ??= _collect().whenComplete(() => _collecting = null);

  Future<void> _collect() async {
    try {
      final raw = await _invoke('snapshot').timeout(timeout);
      if (raw is! Map || raw['schema'] != 1 || raw['events'] is! List) {
        collectionStatus = 'unavailable';
        return;
      }
      archive.merge(raw['events'] as List);
      final supported = raw['capabilities'];
      capabilities = supported is List
          ? List.unmodifiable(supported
              .whereType<String>()
              .where(const {
                'androidExit',
                'androidUncaught',
                'metricKit',
                'mainThreadWatchdog',
                'dartHeartbeat'
              }.contains)
              .toSet())
          : const [];
      collectionStatus = 'available';
      // The report can use valid in-memory evidence even when storage is slow.
      unawaited(archive.flush());
    } on TimeoutException {
      collectionStatus = 'timedOut';
    } catch (_) {
      collectionStatus = 'unavailable';
    }
  }

  Future<void> heartbeat() async {
    try {
      await _invoke('heartbeat').timeout(timeout);
    } catch (_) {/* Unsupported platforms do not break the app. */}
  }
}

/// Error hooks intentionally omit error.toString(). Existing handlers still run.
class RuntimeDiagnostics with WidgetsBindingObserver {
  RuntimeDiagnostics({NativeDiagnostics? diagnostics})
      : diagnostics = diagnostics ?? NativeDiagnostics.app;
  static final app = RuntimeDiagnostics();
  final NativeDiagnostics diagnostics;
  Timer? _timer;
  bool _started = false;
  bool _active = true;
  bool _beating = false;
  int _sequence = 0;
  String _version = 'unknown';
  String _build = 'unknown';
  FlutterExceptionHandler? _previousFlutter;
  bool Function(Object, StackTrace)? _previousDart;
  late final FlutterExceptionHandler _flutterHandler = (details) {
    _record('flutterError', details.stack);
    _previousFlutter?.call(details);
  };
  late final bool Function(Object, StackTrace) _dartHandler = (error, stack) {
    _record('dartError', stack);
    return _previousDart?.call(error, stack) ?? false;
  };

  Future<void> start() async {
    if (_started) return;
    _started = true;
    _previousFlutter = FlutterError.onError;
    _previousDart = PlatformDispatcher.instance.onError;
    FlutterError.onError = _flutterHandler;
    PlatformDispatcher.instance.onError = _dartHandler;
    WidgetsBinding.instance.addObserver(this);
    _active = WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    if (_active) _startTimer();
    try {
      final info =
          await PackageInfo.fromPlatform().timeout(const Duration(seconds: 2));
      _version = diagnosticVersionPattern.hasMatch(info.version)
          ? info.version
          : 'unknown';
      _build = diagnosticBuildPattern.hasMatch(info.buildNumber)
          ? info.buildNumber
          : 'unknown';
    } catch (_) {/* Early errors can still be retained with unknown version. */}
  }

  void _record(String kind, StackTrace? stack) {
    try {
      final now = DateTime.now();
      final locations = _dartLocation
          .allMatches(stack?.toString() ?? '')
          .take(16)
          .map((m) => 'dart:${m[1]}:${m[2]}:${m[3]}')
          .toList();
      final os = diagnosticOsVersionPattern
              .firstMatch(Platform.operatingSystemVersion)
              ?.group(1) ??
          'unknown';
      diagnostics.archive.merge([
        {
          'id':
              '${now.microsecondsSinceEpoch.toRadixString(16)}-${(++_sequence).toRadixString(16)}',
          'atMs': now.millisecondsSinceEpoch,
          'kind': kind,
          'source': 'flutter',
          'platform': 'dart',
          'evidence': 'uncaught',
          'version': _version,
          'build': _build,
          'osVersion': os,
          'versionSource': 'process',
          'buildMode': kReleaseMode
              ? 'release'
              : kProfileMode
                  ? 'profile'
                  : 'debug',
          'timeBasis': 'exact',
          'frames': locations,
        }
      ]);
      unawaited(diagnostics.archive.flush());
    } catch (_) {/* Error reporting cannot replace the original error. */}
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _heartbeat());
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
  }

  /// Whether the 1 s heartbeat timer exists. It only runs while resumed.
  @visibleForTesting
  bool get heartbeatTimerActive => _timer?.isActive ?? false;

  void _heartbeat() {
    if (!_started || !_active || _beating) return;
    _beating = true;
    unawaited(diagnostics.heartbeat().whenComplete(() => _beating = false));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed;
    if (_active) {
      if (_started) _startTimer();
      _heartbeat();
      unawaited(diagnostics.collect());
    } else {
      // No wakeups while backgrounded; the heartbeat would only early-return.
      _stopTimer();
      unawaited(diagnostics.archive.flush());
    }
  }

  void dispose() {
    if (!_started) return;
    _started = false;
    _stopTimer();
    WidgetsBinding.instance.removeObserver(this);
    if (identical(FlutterError.onError, _flutterHandler))
      FlutterError.onError = _previousFlutter;
    if (identical(PlatformDispatcher.instance.onError, _dartHandler)) {
      PlatformDispatcher.instance.onError = _previousDart;
    }
  }
}

Future<void> openNativeDiagnosticArchive() async {
  try {
    final support = await getApplicationSupportDirectory();
    await NativeDiagnostics.app.archive
        .attach(File('${support.path}/native-diagnostics/merged.json'));
  } catch (_) {/* In-memory evidence remains available. */}
  await NativeDiagnostics.app.collect();
}
