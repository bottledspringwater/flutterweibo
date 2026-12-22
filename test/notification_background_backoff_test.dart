import 'dart:io';
import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/diagnostics/diagnostic_log.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/messages/notifications/background_backoff.dart';
import 'package:flutterweibo/messages/notifications/background_check_record.dart';
import 'package:flutterweibo/messages/notifications/notification_background_runner.dart';
import 'package:flutterweibo/messages/notifications/notification_store.dart';
import 'package:flutterweibo/messages/notifications/notification_types.dart';
import 'package:flutterweibo/messages/unread_counts.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_transport.dart';

class _Delivery implements NotificationDelivery {
  @override
  Future<bool> granted() async => true;
  @override
  Future<bool> requestPermission() async => true;
  @override
  Future<void> cancel(int id) async {}
  @override
  Future<bool> sendTestNotification() async => false;
  @override
  Future<void> show(NotificationNotice notice) async {}
}

void main() {
  late Directory dir;
  late NotificationStore store;
  late MemoryBackgroundBackoffStore backoff;
  var stops = 0, reads = 0;
  late int nowMs;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('background-backoff-');
    store = NotificationStore(path: '${dir.path}/state.db');
    backoff = MemoryBackgroundBackoffStore();
    final today = DateTime.now();
    nowMs = DateTime(today.year, today.month, today.day - 1, 12)
        .millisecondsSinceEpoch;
    stops = 0;
    reads = 0;
    await store.bind(const NotificationIdentity(
        uid: '1', fingerprint: 'secret', userAgent: 'agent'));
    await store.setEnabled(true);
  });
  tearDown(() async {
    await store.close();
    await dir.delete(recursive: true);
  });
  NotificationBackgroundRunner runner(
          Future<UnreadCounts> Function(NotificationIdentity)? load) =>
      NotificationBackgroundRunner(
          store: store,
          delivery: _Delivery(),
          diagnostics: DiagnosticLog(),
          backoff: backoff,
          stopSchedule: () async => stops++,
          now: () => DateTime.fromMillisecondsSinceEpoch(nowMs),
          load: load ??
              (_) async {
                reads++;
                return const UnreadCounts(comments: 1);
              },
          wifiAvailable: () async => true);

  test('backoff schedule keeps the first retry on cadence, then doubles to 2h',
      () {
    var state = BackgroundBackoffState.none;
    final minutes = <int>[];
    for (var i = 0; i < 6; i++) {
      state = state.failed(0);
      minutes.add(Duration(milliseconds: state.retryAtMs).inMinutes);
    }
    expect(minutes, [14, 29, 59, 119, 120, 120]);
    expect(state.failures, 6);
  });

  test('disabled and signed-out stop the job, expiry backs off',
      () async {
    await store.setEnabled(false);
    await runner(null).run();
    expect(stops, 1);
    await store.setEnabled(true);
    await runner((_) async =>
        throw const FeedException('session', needsSession: true)).run();
    expect((await store.backgroundChecks()).first.reason,
        BackgroundCheckReason.sessionExpired);
    expect(stops, 1);
    expect(backoff.state.failures, 1);
    expect(backoff.state.rateLimited, isFalse);
    await store.bind(null);
    await runner(null).run();
    expect((await store.backgroundChecks()).first.reason,
        BackgroundCheckReason.signedOut);
    expect(stops, 2);
  });

  test('healthy, foreground and network-failed checks keep the job', () async {
    await runner(null).run();
    await store.foreground(true);
    await runner(null).run();
    await store.foreground(false);
    await runner((_) async => throw const SocketException('offline')).run();
    expect(stops, 0);
  });

  test('rate-limited 403 or challenge keeps the periodic job and backs off',
      () async {
    await runner((_) async => throw const FeedException('challenge',
        needsSession: true, rateLimited: true)).run();
    final record = (await store.backgroundChecks()).first;
    expect(record.reason, BackgroundCheckReason.rateLimited);
    expect(record.state, BackgroundCheckState.failed);
    expect((await backoff.read()).failures, 1);
    expect((await backoff.read()).rateLimited, isTrue);
    expect((await backoff.read()).retryAtMs,
        nowMs + const Duration(minutes: 30).inMilliseconds);
    final skipped = runner(null);
    await skipped.run();
    expect(reads, 0);
    expect(skipped.terminalState, BackgroundCheckState.skipped);
    expect(skipped.terminalReason, BackgroundCheckReason.rateLimited);
    expect(skipped.nextBackoffState.rateLimited, isTrue);
    expect(stops, 0);
  });

  test('local pause expires without adding failures', () async {
    final until = nowMs + 60000;
    await runner((_) async => throw FeedException('paused',
        rateLimited: true, localPauseUntilMs: until)).run();
    expect(backoff.state.retryAtMs, until);
    expect(backoff.state.failures, 0);
    expect(backoff.state.rateLimited, isTrue);
    nowMs = until - 1;
    final skipped = runner(null);
    await skipped.run();
    expect(skipped.terminalReason, BackgroundCheckReason.rateLimited);
    expect(reads, 0);
    nowMs = until;
    final resumed = runner(null);
    await resumed.run();
    expect(resumed.terminalState, BackgroundCheckState.checked);
    expect(reads, 1);
    expect(backoff.state.isIdle, isTrue);
  });

  test('local pauses clamp at two hours and preserve longer waits', () {
    final state = BackgroundBackoffState.none.failed(nowMs, epoch: 'owner');
    final shorter = state.deferUntil(nowMs + 60000, nowMs);
    expect(shorter.retryAtMs, state.retryAtMs);
    expect(shorter.failures, 1);
    expect(shorter.epoch, 'owner');
    final capped = shorter.deferUntil(
        nowMs + const Duration(days: 1).inMilliseconds, nowMs);
    expect(capped.retryAtMs, nowMs + const Duration(hours: 2).inMilliseconds);
    expect(capped.failures, 1);
  });

  test('scheduler and background GET share a pause', () async {
    final clock = Clock(() => DateTime.fromMillisecondsSinceEpoch(nowMs));
    await withClock(clock, () async {
      final session = WebSession();
      final transport = WeiboTransport(session);
      addTearDown(session.dispose);
      addTearDown(transport.close);
      session.requests.noteRateLimit();
      final until = nowMs + 60000;
      final paused = throwsA(isA<FeedException>().having(
          (e) => e.withContext(source: 'test').localPauseUntilMs,
          'deadline',
          until));
      expect(session.requests.check, paused);
      final uri = Uri.https('m.weibo.cn', '/api/config');
      await expectLater(
          transport.getJson(uri, background: true, bypassCache: true), paused);
      await runner((_) async {
        await transport.getJson(uri, background: true);
        return const UnreadCounts();
      }).run();
      expect(backoff.state.retryAtMs, until);
      expect(backoff.state.failures, 0);
      nowMs = until;
      expect(session.requests.rateLimitedUntil, isNull);
    });
  });

  test('consecutive network failures back off and success resets', () async {
    Future<UnreadCounts> offline(NotificationIdentity _) async {
      reads++;
      throw const SocketException('offline');
    }

    await runner(offline).run();
    expect((await backoff.read()).failures, 1);
    // Next 15-minute run is on time and tries again.
    nowMs += const Duration(minutes: 15).inMilliseconds;
    await runner(offline).run();
    expect(reads, 2);
    expect((await backoff.read()).failures, 2);
    // 15 minutes later the second backoff (29 min) still blocks the network.
    nowMs += const Duration(minutes: 15).inMilliseconds;
    await runner(offline).run();
    expect(reads, 2);
    expect((await store.backgroundChecks()).first.state,
        BackgroundCheckState.skipped);
    expect((await backoff.read()).failures, 2);
    // After the window expires a successful check clears the backoff.
    nowMs += const Duration(minutes: 15).inMilliseconds;
    await runner(null).run();
    expect(reads, 3);
    expect((await backoff.read()).isIdle, isTrue);
    expect(stops, 0);
  });

  test('rate limits double to two hours and retain their epoch on clamp', () {
    var state = BackgroundBackoffState.none;
    const now = 1000;
    for (final minutes in [30, 60, 120, 120]) {
      state = state.rateLimitFailed(now, epoch: 'owned');
      expect(state.retryAtMs, now + Duration(minutes: minutes).inMilliseconds);
      expect(state.rateLimited, isTrue);
    }
    expect(state.clamped(0).rateLimited, isTrue);
    expect(state.forEpoch('owned'), same(state));
    expect(state.forEpoch('other'), BackgroundBackoffState.none);
    expect(state.failed(now).rateLimited, isFalse);
  });

  test('file backed backoff round-trips and ignores corrupt data', () async {
    final file = File('${dir.path}/backoff.json');
    final files = FileBackgroundBackoffStore(() => file);
    expect((await files.read()).isIdle, isTrue);
    await files.write(const BackgroundBackoffState(failures: 3, retryAtMs: 42));
    final read = await files.read();
    expect((read.failures, read.retryAtMs), (3, 42));
    await files.write(read.rateLimitFailed(42, epoch: 'current'));
    final limited = await files.read();
    expect(limited.rateLimited, isTrue);
    expect(limited.epoch, 'current');
    await file.writeAsString('{"failures":1,"retryAtMs":42,"epoch":"legacy"}');
    expect((await files.read()).rateLimited, isFalse);
    await file.writeAsString('{nope');
    expect((await files.read()).isIdle, isTrue);
    await files.write(BackgroundBackoffState.none);
    expect(await file.exists(), isFalse);
  });
}
