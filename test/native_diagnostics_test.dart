import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:flutterweibo/diagnostics/native_diagnostics.dart';

Map<String, Object> incident(int at, {String id = 'ab12'}) => {
      'id': id,
      'atMs': at,
      'kind': 'crash',
      'platform': 'android',
      'source': 'androidExit',
      'evidence': 'system',
      'version': '0.2.0',
      'build': '7',
      'osVersion': '16',
      'buildMode': 'release',
      'versionSource': 'process',
      'timeBasis': 'exact',
      'reason': 5,
      'frames': ['java:com.flutterweibo.app.MainActivity.onCreate:42'],
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime.utc(2026, 11, 28, 10);
  final privateHome = ['', 'Users', 'private'].join('/');

  test(
      'schema strips private payload and invalid frames, retaining original version',
      () {
    final archive = NativeDiagnosticArchive(now: () => now);
    archive.merge([
      {
        ...incident(now.millisecondsSinceEpoch),
        'cookie': 'secret-cookie',
        'message': 'private conversation',
        'frames': [
          'java:com.flutterweibo.app.MainActivity.onCreate:42',
          '$privateHome/account/password.dart:42',
          'https://weibo.com/?token=secret',
          'image:12345678-1234-1234-1234-123456789abc:1234',
        ]
      },
      {...incident(now.millisecondsSinceEpoch, id: 'cd34'), 'source': 'secret'},
      {
        ...incident(now.millisecondsSinceEpoch, id: 'ef56'),
        'evidence': 'invented'
      },
    ]);
    final saved = archive.snapshot().single;
    expect(saved['version'], '0.2.0');
    expect(saved['frames'], hasLength(2));
    final encoded = jsonEncode(saved);
    for (final text in ['secret', 'private', 'Users', 'cookie', 'token']) {
      expect(encoded, isNot(contains(text)));
    }
  });

  test(
      'repeated imports deduplicate and cap history at 32 incidents for 30 days',
      () {
    final archive = NativeDiagnosticArchive(now: () => now);
    final entries = List.generate(
        40,
        (i) => incident(now.millisecondsSinceEpoch - i * 1000,
            id: i.toRadixString(16)));
    archive.merge(entries);
    archive.merge(entries);
    archive.merge([
      incident(now.subtract(const Duration(days: 31)).millisecondsSinceEpoch,
          id: 'ffff'),
      incident(now.add(const Duration(days: 1)).millisecondsSinceEpoch,
          id: 'eeee'),
    ]);
    expect(archive.snapshot(), hasLength(32));
    expect(archive.snapshot().last['id'], '0');
    expect(() => archive.snapshot().first['id'] = 'a', throwsUnsupportedError);
    expect(() => (archive.snapshot().last['frames'] as List).add('private'),
        throwsUnsupportedError);
  });

  test('archive survives restarts, rejects corrupt or oversized disk data',
      () async {
    final directory =
        await Directory.systemTemp.createTemp('native-diagnostics-');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/incidents.json');
    final archive = NativeDiagnosticArchive(now: () => now);
    await archive.attach(file);
    archive.merge([incident(now.millisecondsSinceEpoch)]);
    await archive.flush();
    final restored = NativeDiagnosticArchive(now: () => now);
    await restored.attach(file);
    restored.merge([incident(now.millisecondsSinceEpoch)]);
    expect(restored.snapshot(), hasLength(1));
    await restored.flush();
    expect(await file.length(), lessThanOrEqualTo(128 * 1024));
    await file.writeAsString('{broken');
    await NativeDiagnosticArchive(now: () => now).attach(file);
    await file.writeAsString(' ' * (128 * 1024 + 1));
    final oversized = NativeDiagnosticArchive(now: () => now);
    await oversized.attach(file);
    expect(oversized.snapshot(), isEmpty);
  });

  test('snapshot failure or timeout preserves previously saved evidence',
      () async {
    final archive = NativeDiagnosticArchive(now: () => now)
      ..merge([incident(now.millisecondsSinceEpoch)]);
    final diagnostics = NativeDiagnostics(
        archive: archive, invoke: (_) async => throw StateError('private'));
    await diagnostics.collect();
    expect(diagnostics.collectionStatus, 'unavailable');
    expect(archive.snapshot(), hasLength(1));
    final stalled = NativeDiagnostics(
        archive: archive,
        invoke: (_) => Completer<Object?>().future,
        timeout: const Duration(milliseconds: 5));
    await stalled.collect();
    expect(stalled.collectionStatus, 'timedOut');
    expect(archive.snapshot(), hasLength(1));
  });

  test(
      'error storms coalesce pending disk work and preserve the latest incident',
      () async {
    final gate = Completer<void>();
    final entered = Completer<void>();
    var writes = 0;
    String? stored;
    late final _DiagnosticFile file;
    file = _DiagnosticFile((value) async {
      writes++;
      if (!entered.isCompleted) entered.complete();
      await gate.future;
      stored = value;
      return file;
    });
    await IOOverrides.runZoned(() async {
      final archive = NativeDiagnosticArchive(now: () => now);
      final attach = archive.attach(file);
      await entered.future;
      final pending = <Future<void>>[];
      for (var i = 0; i < 200; i++) {
        archive.merge([
          incident(now.millisecondsSinceEpoch - 200 + i,
              id: i.toRadixString(16))
        ]);
        pending.add(archive.flush());
      }
      gate.complete();
      await Future.wait([attach, ...pending]);
      expect(writes, lessThanOrEqualTo(2));
      expect(jsonDecode(stored!) as List, hasLength(32));
      expect(stored, contains('"id":"c7"'));
    }, createFile: (_) => file);
  });

  test('bridge accepts only schema1 and fixed capability tags', () async {
    final archive = NativeDiagnosticArchive(now: () => now);
    var schema = 2;
    final diagnostics = NativeDiagnostics(
        archive: archive,
        invoke: (_) async => {
              'schema': schema,
              'events': [incident(now.millisecondsSinceEpoch)],
              'capabilities': ['androidExit', 'dartHeartbeat', 'secret-cookie'],
            });
    await diagnostics.collect();
    expect(archive.snapshot(), isEmpty);
    schema = 1;
    await diagnostics.collect();
    expect(archive.snapshot(), hasLength(1));
    expect(diagnostics.capabilities, ['androidExit', 'dartHeartbeat']);
  });

  test(
      'slow diagnostic disk cannot block collection or access to in-memory evidence',
      () async {
    final gate = Completer<void>();
    final entered = Completer<void>();
    late final _DiagnosticFile file;
    file = _DiagnosticFile((_) async {
      if (!entered.isCompleted) entered.complete();
      await gate.future;
      return file;
    });
    await IOOverrides.runZoned(() async {
      final archive = NativeDiagnosticArchive(now: () => now);
      final attach = archive.attach(file);
      await entered.future;
      final diagnostics = NativeDiagnostics(
          archive: archive,
          invoke: (_) async => {
                'schema': 1,
                'events': [incident(now.millisecondsSinceEpoch)],
                'capabilities': [],
              });
      try {
        await diagnostics.collect().timeout(const Duration(milliseconds: 100));
        expect(archive.snapshot(), hasLength(1));
        expect(diagnostics.collectionStatus, 'available');
      } finally {
        gate.complete();
        await attach;
      }
    }, createFile: (_) => file);
  });

  testWidgets(
      'runtime hooks preserve previous handlers and record only safe locations',
      (tester) async {
    PackageInfo.setMockInitialValues(
        appName: 'test',
        packageName: 'private',
        version: '0.3.0',
        buildNumber: '9',
        buildSignature: 'private');
    final calls = <String>[];
    final diagnostics = NativeDiagnostics(invoke: (method) async {
      calls.add(method);
      return {'schema': 1, 'events': [], 'capabilities': []};
    });
    var flutterCalls = 0;
    var dartCalls = 0;
    final previousFlutter = FlutterError.onError;
    final previousDart = PlatformDispatcher.instance.onError;
    FlutterError.onError = (_) => flutterCalls++;
    PlatformDispatcher.instance.onError = (_, __) {
      dartCalls++;
      return true;
    };
    final runtime = RuntimeDiagnostics(diagnostics: diagnostics);
    addTearDown(() {
      runtime.dispose();
      FlutterError.onError = previousFlutter;
      PlatformDispatcher.instance.onError = previousDart;
    });
    await runtime.start();
    final stack = StackTrace.fromString(
        '#0 App.run (package:flutterweibo/main.dart:42:5)\n'
        '#1 private ($privateHome/password.dart:2:3)');
    FlutterError.onError!(
        FlutterErrorDetails(exception: StateError('secret'), stack: stack));
    expect(
        PlatformDispatcher.instance.onError!(StateError('private chat'), stack),
        isTrue);
    expect(flutterCalls, 1);
    expect(dartCalls, 1);
    expect(diagnostics.archive.snapshot(), hasLength(2));
    expect(jsonEncode(diagnostics.archive.snapshot()),
        contains('dart:package:flutterweibo/main.dart:42:5'));
    expect(
        jsonEncode(diagnostics.archive.snapshot()), isNot(contains('private')));
    expect(
        jsonEncode(diagnostics.archive.snapshot()), isNot(contains('secret')));
    expect(diagnostics.archive.snapshot().last['build'], '9');
    expect(runtime.heartbeatTimerActive, isTrue);
    runtime.didChangeAppLifecycleState(AppLifecycleState.paused);
    // The 1 s timer is gone while backgrounded, not merely early-returning.
    expect(runtime.heartbeatTimerActive, isFalse);
    final before = calls.where((m) => m == 'heartbeat').length;
    await tester.pump(const Duration(seconds: 3));
    expect(calls.where((m) => m == 'heartbeat'), hasLength(before));
    runtime.didChangeAppLifecycleState(AppLifecycleState.resumed);
    expect(runtime.heartbeatTimerActive, isTrue);
    await tester.pump(const Duration(seconds: 1));
    expect(calls.where((m) => m == 'heartbeat').length, greaterThan(before));
    runtime.dispose();
    expect(runtime.heartbeatTimerActive, isFalse);
  });
}

// Slow storage boundary, so a burst arrives during an actual pending write.
class _DiagnosticFile implements File {
  _DiagnosticFile(this.write);
  final Future<File> Function(String) write;
  @override
  String get path => '/private/tmp/native-diagnostics-fixture.json';
  @override
  Directory get parent => Directory.systemTemp;
  @override
  Future<bool> exists() async => false;
  @override
  Future<File> writeAsString(String contents,
          {FileMode mode = FileMode.write,
          Encoding encoding = utf8,
          bool flush = false}) =>
      write(contents);
  @override
  Future<File> rename(String newPath) async => this;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
