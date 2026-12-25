import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/diagnostics/diagnostic_log.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/copy.dart';
import 'package:flutterweibo/messages/unread_counts.dart';
import 'package:flutterweibo/messages/notifications/background_backoff.dart';
import 'package:flutterweibo/messages/notifications/background_check_record.dart';
import 'package:flutterweibo/messages/notifications/notification_background.dart';
import 'package:flutterweibo/messages/notifications/notification_background_runner.dart';
import 'package:flutterweibo/messages/notifications/notification_keepalive_bridge.dart';
import 'package:flutterweibo/messages/notifications/notification_store.dart';
import 'package:flutterweibo/messages/notifications/notification_sync.dart';
import 'package:flutterweibo/messages/notifications/notification_types.dart';

class _Delivery implements NotificationDelivery {
  bool allowed = true, fail = false;
  final shown = <NotificationNotice>[];
  @override
  Future<bool> granted() async => allowed;
  @override
  Future<bool> requestPermission() async => allowed;
  @override
  Future<void> cancel(int id) async {}
  @override
  Future<bool> sendTestNotification() async => false;
  @override
  Future<void> show(NotificationNotice notice) async {
    if (fail) throw StateError('private message');
    shown.add(notice);
  }
}

class _AcknowledgementFailsStore extends NotificationStore {
  _AcknowledgementFailsStore(String path) : super(path: path);
  @override
  Future<void> acknowledge(NotificationNotice notice) async =>
      throw StateError('acknowledgement storage unavailable');
}

void main() {
  test(
      'keepalive arguments bound the empty streak and default invalid deadlines',
      () {
    const defaults = (previousEmpty: 1, deadline: Duration(seconds: 20));
    expect(parseKeepAliveEntrypointArgs([]), defaults);
    expect(parseKeepAliveEntrypointArgs(['tick', 'x', '0']), defaults);
    expect(parseKeepAliveEntrypointArgs(['tick', '-5', '-1']).previousEmpty, 0);
    expect(parseKeepAliveEntrypointArgs(['tick', '1234', '8500']),
        (previousEmpty: 1000, deadline: Duration(milliseconds: 8500)));
  });

  late Directory dir;
  late NotificationStore store;
  late _Delivery delivery;
  late DiagnosticLog log;
  var reads = 0;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('background-runner-');
    store = NotificationStore(path: '${dir.path}/state.db');
    delivery = _Delivery();
    log = DiagnosticLog();
    reads = 0;
    await store.bind(const NotificationIdentity(
        uid: '1', fingerprint: 'secret', userAgent: 'agent'));
    await store.setEnabled(true);
    await store.setQuietHours(false);
  });
  tearDown(() async {
    await store.close();
    await dir.delete(recursive: true);
  });
  NotificationBackgroundRunner runner(
          {Future<UnreadCounts> Function(NotificationIdentity)? load,
          Future<bool> Function()? wifi,
          Future<void> Function()? prepare,
          Duration? deadline,
          DateTime Function()? now,
          BackgroundBackoffStore? backoff,
          bool ignoreQuietHours = false,
          bool ignoreForeground = false,
          bool ignoreBackoff = false}) =>
      NotificationBackgroundRunner(
          store: store,
          delivery: delivery,
          diagnostics: log,
          prepare: prepare,
          now: now,
          backoff: backoff,
          ignoreQuietHours: ignoreQuietHours,
          ignoreForeground: ignoreForeground,
          ignoreBackoff: ignoreBackoff,
          load: load ??
              (_) async {
                reads++;
                return const UnreadCounts(comments: 1);
              },
          wifiAvailable: wifi ?? () async => true,
          deadline: deadline ?? const Duration(seconds: 20),
          version: '1.2.0',
          build: '3');

  test(
      'real worker path distinguishes a completed read, commit and system submission',
      () async {
    await NotificationSync(store: store, delivery: delivery)
        .run(observed: const UnreadCounts(comments: 0));
    final check = runner();
    expect(await check.run(), isTrue);
    expect(check.terminalState, BackgroundCheckState.checked);
    expect(check.notificationsSubmitted, 1);
    final tick = buildKeepAliveTickResult(
        runner: check,
        prefs: await store.read(),
        consecutiveEmpty: 0,
        localNow: DateTime(2026, 12, 1, 12));
    expect(tick.notificationsSubmitted, 1);
    expect(tick.toMap()['notificationsSubmitted'], 1);
    final record = (await store.backgroundChecks()).single;
    expect(reads, 1);
    expect(record.state, BackgroundCheckState.checked);
    expect(record.readSucceeded && record.persisted, isTrue);
    expect(record.notificationsSubmitted, 1);
    expect(record.version, '1.2.0');
    expect(log.snapshot().last['outcome'], 'succeeded');
  });

  test('quiet hours skip checks until disabled or explicitly bypassed',
      () async {
    await store.setQuietHours(true);
    final today = DateTime.now();
    DateTime now() => DateTime(today.year, today.month, today.day - 1, 4);
    final skipped = runner(now: now);
    await skipped.run();
    expect(skipped.terminalReason, BackgroundCheckReason.quietHours);
    expect(skipped.terminalState, BackgroundCheckState.skipped);
    expect(reads, 0);
    final tick = buildKeepAliveTickResult(
        runner: skipped,
        prefs: (await store.read()).copy(keepAlive: true),
        consecutiveEmpty: 1,
        localNow: now());
    expect(tick.nextDelayMs, const Duration(hours: 4).inMilliseconds);
    expect(tick.stopService, isFalse);

    await runner(now: now, ignoreQuietHours: true).run();
    expect(reads, 1);
    await store.setQuietHours(false);
    await runner(now: now).run();
    expect(reads, 2);
  });

  test('keepalive exports server rate limits only for the checked epoch',
      () async {
    final check = runner(
        load: (_) async => throw const FeedException('rate limit',
            rateLimited: true, needsSession: true));
    await check.run();
    final prefs = (await store.read()).copy(keepAlive: true);
    final now = DateTime.now();
    KeepAliveTickResult outcome(NotificationPreferences prefs) =>
        buildKeepAliveTickResult(
            runner: check, prefs: prefs, localNow: now, consecutiveEmpty: 0);
    expect(check.terminalReason, BackgroundCheckReason.rateLimited);
    expect(log.snapshot().last['outcome'], 'failed');
    final current = outcome(prefs);
    expect(current.rateLimitedUntilMs, check.nextBackoffState.retryAtMs);
    expect(current.cooldownUntilMs, 0);
    expect(current.stopService, isFalse);
    expect(outcome(prefs.copy(epoch: 'replacement')).rateLimitedUntilMs, 0);
    expect(outcome(prefs.copy(keepAlive: false)).stopService, isTrue);
  });

  test('foreground and backoff can be bypassed independently', () async {
    await store.foreground(true);
    final prefs = await store.read();
    final backoff = MemoryBackgroundBackoffStore(BackgroundBackoffState.none
        .rateLimitFailed(DateTime.now().millisecondsSinceEpoch,
            epoch: prefs.epoch));
    final foreground = runner(backoff: backoff, ignoreBackoff: true);
    await foreground.run();
    expect(foreground.terminalReason, BackgroundCheckReason.foreground);

    final waiting = runner(backoff: backoff, ignoreForeground: true);
    await waiting.run();
    expect(waiting.terminalReason, BackgroundCheckReason.rateLimited);
    expect(reads, 0);

    final manual =
        runner(backoff: backoff, ignoreForeground: true, ignoreBackoff: true);
    await manual.run();
    expect(reads, 1);
    expect(manual.terminalState, BackgroundCheckState.checked);
    expect(manual.nextBackoffState.isIdle, isTrue);
  });

  test(
      'disabled, WiFi restriction, foreground and busy lease are skipped without reads',
      () async {
    await store.setEnabled(false);
    await runner().run();
    expect((await store.backgroundChecks()).first.reason,
        BackgroundCheckReason.disabled);
    await store.setEnabled(true);
    await store.setWifiOnly(true);
    await runner(wifi: () async => false).run();
    expect((await store.backgroundChecks()).first.reason,
        BackgroundCheckReason.wifiRequired);
    await store.setWifiOnly(false);
    await store.foreground(true);
    await runner().run();
    expect((await store.backgroundChecks()).first.reason,
        BackgroundCheckReason.foreground);
    await store.foreground(false);
    final lease = (await store.acquire())!;
    await runner().run();
    expect((await store.backgroundChecks()).first.reason,
        BackgroundCheckReason.busy);
    await store.release(lease);
    expect(reads, 0);
    expect(
        (await store.backgroundChecks())
            .every((r) => !r.readSucceeded && !r.persisted),
        isTrue);
  });

  test('unknown counters do not claim persistence or checked success',
      () async {
    await runner(load: (_) async => const UnreadCounts()).run();
    final record = (await store.backgroundChecks()).single;
    expect(record.readSucceeded, isTrue);
    expect(record.persisted, isFalse);
    expect(record.state, BackgroundCheckState.skipped);
    expect(record.reason, BackgroundCheckReason.noData);
  });

  test('permission and submission failure preserve successful check evidence',
      () async {
    delivery.allowed = false;
    await runner().run();
    var record = (await store.backgroundChecks()).first;
    expect(record.state, BackgroundCheckState.checked);
    expect(record.reason, BackgroundCheckReason.permissionOff);
    expect(record.notificationsSubmitted, 0);
    delivery.allowed = true;
    delivery.fail = true;
    await runner(load: (_) async => const UnreadCounts(comments: 2)).run();
    record = (await store.backgroundChecks()).first;
    expect(record.state, BackgroundCheckState.checked);
    expect(record.reason, BackgroundCheckReason.deliveryFailed);
    expect(record.notificationFailures, 1);
    expect(record.notificationsSubmitted, 0);
    final lease = (await store.acquire())!;
    expect(await store.pending(lease), hasLength(1));
    await store.release(lease);
  });

  test('OS submission stays recorded when outbox acknowledgement fails',
      () async {
    await NotificationSync(store: store, delivery: delivery)
        .run(observed: const UnreadCounts(comments: 0));
    await store.close();
    store = _AcknowledgementFailsStore('${dir.path}/state.db');
    await runner().run();
    final record = (await store.backgroundChecks()).single;
    expect(delivery.shown, hasLength(1));
    expect(record.notificationsSubmitted, 1);
    expect(record.notificationFailures, 0);
    expect(record.reason, BackgroundCheckReason.none);
    final lease = (await store.acquire())!;
    expect(await store.pending(lease), hasLength(1));
    await store.release(lease);
  });

  test('account change during preflight never reads under the old run scope',
      () async {
    await runner(
        prepare: () => store.bind(const NotificationIdentity(
            uid: '2', fingerprint: 'other-account', userAgent: 'agent'))).run();
    expect(reads, 0);
    expect(delivery.shown, isEmpty);
    expect(await store.backgroundChecks(), isEmpty);
  });

  test('failed diagnostic preparation does not block the unread check',
      () async {
    await runner(
        prepare: () async => throw StateError('cache path unavailable')).run();
    final record = (await store.backgroundChecks()).single;
    expect(reads, 1);
    expect(record.state, BackgroundCheckState.checked);
    expect(record.readSucceeded && record.persisted, isTrue);
  });

  test(
      'session rejection and network failure have fixed reasons without error text',
      () async {
    await runner(
        load: (_) async => throw const FeedException(Copy.unableToLoad,
            needsSession: true)).run();
    expect((await store.backgroundChecks()).first.reason,
        BackgroundCheckReason.sessionExpired);
    await runner(
            load: (_) async => throw const SocketException('secret server URL'))
        .run();
    final record = (await store.backgroundChecks()).first;
    expect(record.reason, BackgroundCheckReason.network);
    expect(record.toReportJson().toString(), isNot(contains('secret')));
  });

  test('timeout cannot be changed to success by a late read completion',
      () async {
    final gate = Completer<UnreadCounts>(), entered = Completer<void>();
    const deadline = Duration(seconds: 17, microseconds: 31);
    final task = runner(
        deadline: deadline,
        load: (_) {
          entered.complete();
          return gate.future;
        });
    late void Function() fireDeadline;
    final work =
        runZoned(task.run, zoneSpecification: ZoneSpecification(createTimer: (
      self,
      parent,
      zone,
      duration,
      callback,
    ) {
      if (duration != deadline) {
        return parent.createTimer(zone, duration, callback);
      }
      // SQLite preflight uses real I/O. Expire the deadline only after the
      // blocked reader has started so load on the host cannot skip it.
      final timer = parent.createTimer(zone, const Duration(days: 1), () {});
      addTearDown(timer.cancel);
      fireDeadline = () {
        timer.cancel();
        zone.run(callback);
      };
      return timer;
    }));
    await entered.future;
    fireDeadline();
    expect(await work, isFalse);
    var record = (await store.backgroundChecks()).single;
    expect(record.state, BackgroundCheckState.timedOut);
    gate.complete(const UnreadCounts(comments: 99));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    record = (await store.backgroundChecks()).single;
    expect(record.state, BackgroundCheckState.timedOut);
    expect(record.readSucceeded || record.persisted, isFalse);
    expect(delivery.shown, isEmpty);
  });

  test('OS stop is cancelled and late callbacks do not finish as checked',
      () async {
    final gate = Completer<UnreadCounts>(), entered = Completer<void>();
    final task = runner(load: (_) {
      entered.complete();
      return gate.future;
    });
    final work = task.run();
    await entered.future;
    task.cancel();
    expect(await work, isFalse);
    expect((await store.backgroundChecks()).single.state,
        BackgroundCheckState.cancelled);
    gate.complete(const UnreadCounts(comments: 99));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect((await store.backgroundChecks()).single.state,
        BackgroundCheckState.cancelled);
  });
}
