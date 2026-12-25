import 'dart:async';
import 'dart:io';
import 'package:flutter/widgets.dart';
import 'package:flutterweibo/app/feed_probe_page.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart' as web;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/diagnostics/diagnostic_log.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/copy.dart';
import 'package:flutterweibo/messages/unread_counts.dart';
import 'package:flutterweibo/messages/notifications/background_backoff.dart';
import 'package:flutterweibo/messages/notifications/background_check_record.dart';
import 'package:flutterweibo/messages/notifications/notification_background.dart';
import 'package:flutterweibo/messages/notifications/notification_background_runner.dart';
import 'package:flutterweibo/messages/notifications/notification_runtime.dart';
import 'package:flutterweibo/messages/notifications/notification_scheduler.dart';
import 'package:flutterweibo/messages/notifications/notification_store.dart';
import 'package:flutterweibo/messages/notifications/notification_sync.dart';
import 'package:flutterweibo/messages/notifications/notification_types.dart';
import 'package:flutterweibo/messages/notifications/notification_unread_reader.dart';
import 'package:flutterweibo/session/cookie_backup.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:workmanager/workmanager.dart';

class _Delivery implements NotificationDelivery {
  final shown = <NotificationNotice>[];
  @override
  Future<bool> granted() async => true;
  @override
  Future<bool> requestPermission() async => true;
  @override
  Future<void> cancel(int id) async {}
  @override
  Future<bool> sendTestNotification() async => false;
  @override
  Future<void> show(NotificationNotice notice) async => shown.add(notice);
}

class _Scheduler implements NotificationScheduler {
  @override
  Future<void> initialize() async {}
  @override
  Future<void> reconcile(NotificationPreferences prefs) async {}
}

class _SlowAcquireStore extends NotificationStore {
  _SlowAcquireStore(String path) : super(path: path);
  final gate = Completer<void>();
  @override
  Future<NotificationLease?> acquire(
      {NotificationPreferences? supersede, bool Function()? isActive}) async {
    await gate.future;
    return super.acquire(supersede: supersede, isActive: isActive);
  }
}

class _GatedBindStore extends NotificationStore {
  _GatedBindStore(String path) : super(path: path);
  Completer<void>? gate;
  bool bound = false;
  final readsBeforeBind = <bool>[];
  @override
  Future<List<int>> bind(NotificationIdentity? identity) async {
    await gate?.future;
    final result = await super.bind(identity);
    bound = true;
    return result;
  }

  @override
  Future<NotificationPreferences> read() {
    readsBeforeBind.add(!bound);
    return super.read();
  }
}

class _LifecycleState extends FeedProbePageState {
  _LifecycleState(this.widget);
  @override
  final FeedProbePage widget;
  @override
  Widget build(BuildContext context) => const SizedBox();
}

class _LifecycleRuntime extends NotificationRuntime {
  _LifecycleRuntime(NotificationStore store)
      : super(store: store, delivery: _Delivery(), scheduler: _Scheduler());
  late Future<void> transition;
  @override
  Future<void> setForeground(bool active, {Duration grace = Duration.zero}) =>
      transition = super.setForeground(active, grace: grace);
}

class _ForegroundStore extends NotificationStore {
  _ForegroundStore(String path) : super(path: path);
  Completer<void>? firstGate;
  final writes = <(bool, Duration)>[];
  int inFlight = 0, maxInFlight = 0;
  @override
  Future<void> foregroundWithGrace(bool active,
      {Duration grace = Duration.zero}) async {
    inFlight++;
    if (inFlight > maxInFlight) maxInFlight = inFlight;
    try {
      final gate = firstGate;
      firstGate = null;
      if (gate != null) await gate.future;
      writes.add((active, grace));
      await super.foregroundWithGrace(active, grace: grace);
    } finally {
      inFlight--;
    }
  }
}

class _SlowBeginStore extends NotificationStore {
  _SlowBeginStore(String path) : super(path: path);
  final entered = Completer<void>();
  final gate = Completer<void>();
  @override
  Future<BackgroundCheckHandle> beginBackgroundCheck(
      {String version = 'unknown',
      String build = 'unknown',
      int? startedAtMs}) async {
    if (!entered.isCompleted) entered.complete();
    await gate.future;
    return super.beginBackgroundCheck(
        version: version, build: build, startedAtMs: startedAtMs);
  }
}

class _MemoryBackup implements CookieBackup {
  List<web.Cookie> cookies = [];
  @override
  Future<List<web.Cookie>> read() async => cookies;
  @override
  Future<void> write(List<web.Cookie> cookies) async =>
      this.cookies = List.of(cookies);
  @override
  Future<void> clear() async => cookies = [];
}

class _MemoryCookies extends SessionCookieStore {
  _MemoryCookies(String sub) {
    values['SUB'] = web.Cookie(name: 'SUB', value: sub);
  }
  final values = <String, web.Cookie>{};
  @override
  Future<List<web.Cookie>> read(web.InAppWebViewController? controller) async =>
      values.values.toList();
  @override
  Future<String> userAgent() async => 'agent';
  @override
  Future<void> write(Cookie cookie) async {
    values[cookie.name] = web.Cookie(
        name: cookie.name,
        value: cookie.value,
        domain: cookie.domain,
        path: cookie.path ?? '/');
  }

  @override
  Future<bool> clear() async {
    values.clear();
    return true;
  }
}

const _owner =
    NotificationIdentity(uid: '1', fingerprint: 'secret', userAgent: 'agent');
const _other =
    NotificationIdentity(uid: '2', fingerprint: 'other', userAgent: 'agent');

void main() {
  late Directory dir;
  late NotificationStore store;
  late MemoryBackgroundBackoffStore backoff;
  var stops = 0, reads = 0;
  var nowMs = DateTime.now().millisecondsSinceEpoch -
      const Duration(days: 1).inMilliseconds;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('audit-v123-notifications-');
    store = NotificationStore(path: '${dir.path}/state.db');
    backoff = MemoryBackgroundBackoffStore();
    stops = 0;
    reads = 0;
    nowMs = DateTime.now().millisecondsSinceEpoch -
        const Duration(days: 1).inMilliseconds;
    await store.bind(_owner);
    await store.setEnabled(true);
    await store.setQuietHours(false);
  });
  tearDown(() async {
    await store.close();
    await dir.delete(recursive: true);
  });

  NotificationBackgroundRunner runner(
          {Future<UnreadCounts> Function(NotificationIdentity)? load,
          Duration deadline = const Duration(seconds: 20),
          _Delivery? delivery,
          bool realClock = false}) =>
      NotificationBackgroundRunner(
          store: store,
          delivery: delivery ?? _Delivery(),
          diagnostics: DiagnosticLog(),
          backoff: backoff,
          deadline: deadline,
          stopSchedule: () async => stops++,
          now: realClock
              ? null
              : () => DateTime.fromMillisecondsSinceEpoch(nowMs),
          load: load ??
              (_) async {
                reads++;
                return const UnreadCounts(comments: 1);
              },
          wifiAvailable: () async => true);

  group('P1 #34 abandoned background sync releases its lease', () {
    test('timeout releases the lease before the runner returns', () async {
      final hung = Completer<UnreadCounts>();
      final started = Completer<void>();
      final ok = await runner(
          realClock: true,
          deadline: const Duration(seconds: 1),
          load: (_) {
            started.complete();
            return hung.future;
          }).run();
      expect(started.isCompleted, isTrue);
      expect(ok, isFalse);
      // Without the release the lease would block everyone for 90 seconds.
      final lease = await store.acquire();
      expect(lease, isNotNull);
      await store.release(lease!);
      // The abandoned sync finishing later (even after close) is harmless.
      await store.close();
      hung.complete(const UnreadCounts(comments: 4));
      await pumpEventQueue();
      store = NotificationStore(path: '${dir.path}/state.db');
    });

    test('OS stop releases the lease before the runner returns', () async {
      final hung = Completer<UnreadCounts>();
      final started = Completer<void>();
      final work = runner(
          realClock: true,
          load: (_) {
            started.complete();
            return hung.future;
          });
      final result = work.run();
      await started.future;
      work.cancel();
      expect(await result, isFalse);
      final lease = await store.acquire();
      expect(lease, isNotNull);
      await store.release(lease!);
      hung.complete(const UnreadCounts(comments: 4));
      await pumpEventQueue();
    });

    test('tracker releases a lease whose acquire lands after close', () async {
      await store.close();
      final slow = _SlowAcquireStore('${dir.path}/state.db');
      store = slow;
      final tracker = NotificationLeaseTracker();
      final sync = NotificationSync(store: slow, delivery: _Delivery()).run(
          observed: const UnreadCounts(comments: 1),
          background: false,
          leases: tracker);
      await pumpEventQueue();
      final closing = tracker.close(wait: const Duration(seconds: 5));
      slow.gate.complete();
      await closing;
      expect(tracker.lease, isNull);
      expect((await sync).reason, isNot(BackgroundCheckReason.none));
      final probe = NotificationStore(path: '${dir.path}/state.db');
      final lease = await probe.acquire();
      expect(lease, isNotNull);
      await probe.close();
    });

    test('tracker release is idempotent and survives a closed store',
        () async {
      final tracker = NotificationLeaseTracker();
      final loading = Completer<UnreadCounts>();
      final entered = Completer<void>();
      final sync = NotificationSync(store: store, delivery: _Delivery()).run(
          load: (_) {
            entered.complete();
            return loading.future;
          },
          leases: tracker);
      await entered.future;
      expect(tracker.lease, isNotNull);
      await tracker.release();
      await tracker.release();
      expect(tracker.lease, isNull);
      await store.close();
      loading.complete(const UnreadCounts(comments: 2));
      // The sync's own finally sees an already-released lease: no throw.
      await sync.then((_) {}, onError: (Object _) {});
      store = NotificationStore(path: '${dir.path}/state.db');
      final lease = await store.acquire();
      expect(lease, isNotNull);
      await store.release(lease!);
    });
  });

  group('P1 #35 account change vs session expiry', () {
    test('reader account mismatch is sessionChanged and keeps the schedule',
        () async {
      expect(NotificationUnreadReader.accountChanged.displayMessage,
          Copy.yourAccountHasChanged);
      expect(
          NotificationBackgroundRunner.isAccountChange(
              NotificationUnreadReader.accountChanged),
          isTrue);
      await runner(load: (_) async => throw NotificationUnreadReader.accountChanged)
          .run();
      final record = (await store.backgroundChecks()).first;
      expect(record.reason, BackgroundCheckReason.sessionChanged);
      expect(record.state, BackgroundCheckState.skipped);
      expect(stops, 0);
      expect((await backoff.read()).isIdle, isTrue);
    });

    test('SUB rotation preserves the baseline until account switch or logout',
        () async {
      await runner().run();
      final before = await store.read();
      const rotated = NotificationIdentity(
          uid: '1', fingerprint: 'rotated', userAgent: 'agent');
      expect(await store.bind(rotated), isEmpty);
      final current = await store.read();
      expect(current.identity?.fingerprint, rotated.fingerprint);
      expect(current.epoch, before.epoch);
      expect(current.ids, before.ids);
      final retired = await store.pendingCancellations();
      expect(before.ids.where(retired.contains), isEmpty);
      expect(await store.hasBaseline(), isTrue);

      final delivery = _Delivery();
      await runner(
              delivery: delivery,
              load: (_) async => const UnreadCounts(comments: 2))
          .run();
      expect(delivery.shown, hasLength(1));

      expect(await store.bind(_other), before.ids);
      expect(await store.pendingCancellations(), containsAll(before.ids));
      expect(await store.hasBaseline(), isFalse);
      await runner().run();
      expect(await store.hasBaseline(), isTrue);
      final other = await store.read();
      expect(await store.bind(null), other.ids);
      expect(await store.pendingCancellations(), containsAll(other.ids));
      expect(await store.hasBaseline(), isFalse);
    });

    test('expiry keeps the schedule and backs off, sign-out stops it', () async {
      await runner(
              load: (_) async =>
                  throw const FeedException(Copy.unableToLoad, needsSession: true))
          .run();
      expect((await store.backgroundChecks()).first.reason,
          BackgroundCheckReason.sessionExpired);
      expect(stops, 0);
      expect((await backoff.read()).failures, 1);
      await store.bind(null);
      await runner().run();
      expect(stops, 1);
    });

    test('expiry does not stop a schedule re-armed under a newer epoch',
        () async {
      await runner(load: (_) async {
        // The app signs in another account while the worker is reading.
        await store.bind(_other);
        throw const FeedException(Copy.unableToLoad, needsSession: true);
      }).run();
      expect(stops, 0);
    });

    test('shouldStopSchedule only cancels for the expected or idle epoch',
        () async {
      final prefs = await store.read();
      expect(
          NotificationBackgroundRunner.shouldStopSchedule(prefs, prefs.epoch),
          isTrue);
      expect(NotificationBackgroundRunner.shouldStopSchedule(prefs, 'old'),
          isFalse);
      expect(NotificationBackgroundRunner.shouldStopSchedule(prefs, null),
          isFalse);
      await store.setEnabled(false);
      expect(
          NotificationBackgroundRunner.shouldStopSchedule(
              await store.read(), 'old'),
          isTrue);
      await store.setEnabled(true);
      await store.bind(null);
      expect(
          NotificationBackgroundRunner.shouldStopSchedule(
              await store.read(), 'old'),
          isTrue);
    });

    test('cancelling on iOS also turns off native BGAppRefresh resubmission',
        () async {
      final calls = <String>[];
      await cancelNotificationSchedule(
          ios: true,
          setBackgroundRefreshEnabled: (enabled) async =>
              calls.add('refresh:$enabled'),
          cancelWork: () async => calls.add('cancel'));
      expect(calls, ['refresh:false', 'cancel']);
      calls.clear();
      await cancelNotificationSchedule(
          ios: false,
          setBackgroundRefreshEnabled: (enabled) async =>
              calls.add('refresh:$enabled'),
          cancelWork: () async => calls.add('cancel'));
      expect(calls, ['cancel']);
      calls.clear();
      await cancelNotificationSchedule(
          ios: true,
          setBackgroundRefreshEnabled: (_) async =>
              throw StateError('no channel in this engine'),
          cancelWork: () async => calls.add('cancel'));
      expect(calls, ['cancel']);
    });
  });

  group('P1 #36 takeTap waits for pending owner binding', () {
    test('tap dispatched before bindVerifiedOwner commits is not discarded',
        () async {
      await store.close();
      final gated = _GatedBindStore('${dir.path}/state.db');
      store = gated;
      final prefs = await gated.read();
      final runtime = NotificationRuntime(
          store: gated, delivery: _Delivery(), scheduler: _Scheduler());
      gated.gate = Completer<void>();
      gated.readsBeforeBind.clear();
      final binding = runtime.bindVerifiedOwner(_owner);
      runtime.queueTap(
          NotificationTap(prefs.epoch, NotificationKind.comments, version: 7));
      final tap = runtime.takeTap(
          verifiedUid: _owner.uid, verifiedFingerprint: _owner.fingerprint);
      await pumpEventQueue();
      expect(gated.readsBeforeBind, isEmpty);
      gated.gate!.complete();
      expect(await tap, isNotNull);
      expect(gated.readsBeforeBind.first, isFalse);
      await binding;
      gated.gate = null;
      await runtime.dispose();
      store = NotificationStore(path: '${dir.path}/state.db');
    });
  });

  group('P1 #37 foreground writes are serialized', () {
    test('hidden and paused release foreground immediately after a fresh read',
        () async {
      final runtime = _LifecycleRuntime(store);
      final session = WebSession();
      final state = _LifecycleState(
          FeedProbePage(session: session, notifications: runtime));
      for (final lifecycle in [
        AppLifecycleState.hidden,
        AppLifecycleState.paused
      ]) {
        await store.foreground(true);
        state.freshUnread.observe('1', 1, 1, const UnreadCounts(direct: 1));
        expect(state.freshUnread.handoff, greaterThan(Duration.zero));
        state.didChangeAppLifecycleState(lifecycle);
        await runtime.transition;
        expect((await store.read()).foregroundUntil,
            lessThanOrEqualTo(DateTime.now().millisecondsSinceEpoch));
      }
      session.dispose();
      await runtime.dispose();
    });

    test('superseded transitions are skipped and never commit out of order',
        () async {
      await store.close();
      final fg = _ForegroundStore('${dir.path}/state.db');
      store = fg;
      final runtime = NotificationRuntime(
          store: fg, delivery: _Delivery(), scheduler: _Scheduler());
      final gate = Completer<void>();
      fg.firstGate = gate;
      final a = runtime.setForeground(false);
      await pumpEventQueue();
      final b = runtime.setForeground(true);
      final c =
          runtime.setForeground(false, grace: const Duration(seconds: 30));
      await pumpEventQueue();
      gate.complete();
      await Future.wait([a, b, c]);
      expect(fg.maxInFlight, 1);
      expect(fg.writes.map((w) => w.$1), isNot(contains(true)));
      expect(fg.writes.last, (false, const Duration(seconds: 30)));
      final until = (await fg.read()).foregroundUntil;
      final now = DateTime.now().millisecondsSinceEpoch;
      expect(until, greaterThan(now));
      expect(until, lessThan(now + const Duration(minutes: 1).inMilliseconds));
      await runtime.dispose();
      store = NotificationStore(path: '${dir.path}/state.db');
    });
  });

  group('P2 #20 backoff epoch and clock jumps', () {
    test('state from another epoch or a legacy build is cleared', () async {
      final prefs = await store.read();
      final far = nowMs + const Duration(hours: 1).inMilliseconds;
      backoff.state =
          BackgroundBackoffState(failures: 3, retryAtMs: far, epoch: 'old');
      await runner().run();
      expect(reads, 1);
      backoff.state = BackgroundBackoffState(failures: 3, retryAtMs: far);
      await runner().run();
      expect(reads, 2);
      backoff.state = BackgroundBackoffState(
          failures: 3, retryAtMs: far, epoch: prefs.epoch);
      await runner().run();
      expect(reads, 2);
      expect((await store.backgroundChecks()).first.reason,
          BackgroundCheckReason.network);
    });

    test('failures persist the epoch and an epoch rotation resets them',
        () async {
      final prefs = await store.read();
      await runner(load: (_) async => throw const SocketException('offline'))
          .run();
      expect(backoff.state.failures, 1);
      expect(backoff.state.epoch, prefs.epoch);
      await store.setEnabled(false);
      await store.setEnabled(true);
      await runner().run();
      expect(reads, 1);
    });

    test('a backward clock jump is clamped to the maximum delay', () async {
      final prefs = await store.read();
      backoff.state = BackgroundBackoffState(
          failures: 4,
          retryAtMs: nowMs + const Duration(days: 30).inMilliseconds,
          epoch: prefs.epoch);
      await runner().run();
      expect(reads, 0);
      expect(backoff.state.retryAtMs,
          nowMs + BackgroundBackoffState.maxDelay.inMilliseconds);
      expect(backoff.state.failures, 4);
      nowMs += BackgroundBackoffState.maxDelay.inMilliseconds + 1;
      await runner().run();
      expect(reads, 1);
      expect(backoff.state.isIdle, isTrue);
      expect(stops, 0);
    });

    test('clamped/waiting/forEpoch unit behaviour', () {
      const s = BackgroundBackoffState(failures: 1, retryAtMs: 100, epoch: 'e');
      expect(identical(s.clamped(0), s), isTrue);
      final jumped = BackgroundBackoffState(
          failures: 1,
          retryAtMs: BackgroundBackoffState.maxDelay.inMilliseconds * 10,
          epoch: 'e');
      expect(jumped.clamped(0).retryAtMs,
          BackgroundBackoffState.maxDelay.inMilliseconds);
      // Still waits, but never longer than maxDelay from now.
      expect(jumped.waiting(0), isTrue);
      expect(jumped.waiting(BackgroundBackoffState.maxDelay.inMilliseconds),
          isTrue);
      expect(s.forEpoch('e'), same(s));
      expect(s.forEpoch('x').isIdle, isTrue);
      expect(s.failed(0, epoch: 'n').epoch, 'n');
      expect(s.failed(0).epoch, 'e');
    });

    test('file store round-trips the epoch and reads legacy files', () async {
      final file = File('${dir.path}/backoff.json');
      final files = FileBackgroundBackoffStore(() => file);
      await files.write(
          const BackgroundBackoffState(failures: 2, retryAtMs: 9, epoch: 'e1'));
      final read = await files.read();
      expect((read.failures, read.retryAtMs, read.epoch), (2, 9, 'e1'));
      await file.writeAsString('{"failures":1,"retryAtMs":5}');
      final legacy = await files.read();
      expect((legacy.failures, legacy.epoch), (1, null));
      expect(legacy.forEpoch('e1').isIdle, isTrue);
    });

    test('a successful foreground sync clears the background backoff',
        () async {
      final shared = MemoryBackgroundBackoffStore(
          const BackgroundBackoffState(failures: 2, retryAtMs: 1 << 50));
      final runtime = NotificationRuntime(
          store: store,
          delivery: _Delivery(),
          scheduler: _Scheduler(),
          backoff: shared);
      await runtime.bindVerifiedOwner(_owner);
      await runtime.observeForeground(const UnreadCounts(comments: 1),
          uid: _owner.uid, fingerprint: _owner.fingerprint);
      await pumpEventQueue();
      expect(shared.state.isIdle, isTrue);
      await runtime.dispose();
      store = NotificationStore(path: '${dir.path}/state.db');
    });
  });

  group('P1-10, P2-02 & P1-09 background lifecycle & SUB rotation', () {
    test('onTaskStopped cancels runner and waits for finally cleanup before returning',
        () async {
      late BackgroundTaskHandler execute;
      BackgroundTaskStoppedHandler? onStopped;
      final loadStarted = Completer<void>();
      final loadGate = Completer<UnreadCounts>();
      final flushEntered = Completer<void>();
      final flushGate = Completer<void>();
      var dispatcherStoreClosed = false;

      bindNotificationDispatcher(
        (handler, {onTaskStopped}) {
          execute = handler;
          onStopped = onTaskStopped;
        },
        createStore: () => NotificationStore(path: '${dir.path}/state.db'),
        createRunner: (bgStore, stop) => NotificationBackgroundRunner(
            store: bgStore,
            delivery: _Delivery(),
            diagnostics: DiagnosticLog(),
            backoff: backoff,
            stopSchedule: stop,
            load: (_) {
              if (!loadStarted.isCompleted) loadStarted.complete();
              return loadGate.future;
            },
            wifiAvailable: () async => true),
        flushDiagnostics: () async {
          if (!flushEntered.isCompleted) flushEntered.complete();
          await flushGate.future;
          dispatcherStoreClosed = true;
        },
        cancelSchedule: () async {},
      );

      final taskFuture = execute('check', null);
      await loadStarted.future;
      // Wait until the sync has acquired the lease and is awaiting load.
      for (var i = 0; i < 40 && (await store.acquire()) != null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }

      var stoppedDone = false;
      final stoppedFuture =
          onStopped!('check', StopReason.unknown).then((_) => stoppedDone = true);
      await flushEntered.future;
      await pumpEventQueue();
      expect(stoppedDone, isFalse);

      flushGate.complete();
      await stoppedFuture;
      expect(stoppedDone, isTrue);
      expect(dispatcherStoreClosed, isTrue);
      expect(await taskFuture, isFalse);

      final lease = await store.acquire();
      expect(lease, isNotNull);
      await store.release(lease!);
      expect((await store.backgroundChecks()).first.state,
          BackgroundCheckState.cancelled);
    });

    test('onTaskStopped honors stopTimeout when finally cleanup hangs',
        () async {
      late BackgroundTaskHandler execute;
      BackgroundTaskStoppedHandler? onStopped;
      final loadStarted = Completer<void>();
      final flushHung = Completer<void>();

      bindNotificationDispatcher(
        (handler, {onTaskStopped}) {
          execute = handler;
          onStopped = onTaskStopped;
        },
        createStore: () => NotificationStore(path: '${dir.path}/state.db'),
        createRunner: (bgStore, stop) => NotificationBackgroundRunner(
            store: bgStore,
            delivery: _Delivery(),
            diagnostics: DiagnosticLog(),
            backoff: backoff,
            stopSchedule: stop,
            load: (_) {
              if (!loadStarted.isCompleted) loadStarted.complete();
              return Completer<UnreadCounts>().future;
            },
            wifiAvailable: () async => true),
        flushDiagnostics: () => flushHung.future,
        cancelSchedule: () async {},
        stopTimeout: const Duration(milliseconds: 60),
      );

      final taskFuture = execute('check', null);
      await loadStarted.future;
      await onStopped!('check', StopReason.unknown)
          .timeout(const Duration(seconds: 1));
      flushHung.complete();
      await taskFuture;
    });

    test(
        'cancel during beginBackgroundCheck finishes record without _recordQueue deadlock',
        () async {
      await store.close();
      final slow = _SlowBeginStore('${dir.path}/state.db');
      store = slow;
      final work = NotificationBackgroundRunner(
          store: slow,
          delivery: _Delivery(),
          diagnostics: DiagnosticLog(),
          backoff: backoff,
          load: (_) async => const UnreadCounts(comments: 1),
          wifiAvailable: () async => true);

      final running = work.run();
      await slow.entered.future;
      work.cancel();
      await pumpEventQueue();
      slow.gate.complete();
      expect(await running.timeout(const Duration(seconds: 1)), isFalse);
      expect((await slow.backgroundChecks()).first.state,
          BackgroundCheckState.cancelled);
    });

    test(
        'deadline timeout during beginBackgroundCheck finishes record without _recordQueue deadlock',
        () async {
      await store.close();
      final slow = _SlowBeginStore('${dir.path}/state.db');
      store = slow;
      final work = NotificationBackgroundRunner(
          store: slow,
          delivery: _Delivery(),
          diagnostics: DiagnosticLog(),
          backoff: backoff,
          deadline: const Duration(milliseconds: 50),
          load: (_) async => const UnreadCounts(comments: 1),
          wifiAvailable: () async => true);

      final running = work.run();
      await slow.entered.future;
      await Future<void>.delayed(const Duration(milliseconds: 90));
      slow.gate.complete();
      expect(await running.timeout(const Duration(seconds: 1)), isFalse);
      expect((await slow.backgroundChecks()).first.state,
          BackgroundCheckState.timedOut);
    });

    test(
        'WebSession.acceptResponseCookies notifies on SUB rotation without bumping generation',
        () async {
      final jar = _MemoryCookies('sub-initial');
      final backup = _MemoryBackup();
      final session = WebSession(store: jar, backup: backup);
      addTearDown(session.dispose);
      await session.restore();
      final initialGeneration = session.generation;
      final initialFingerprint = session.loginFingerprint;
      expect(initialFingerprint, isNotNull);
      var notifications = 0;
      session.addListener(() => notifications++);

      await session.acceptResponseCookies(
          [Cookie('OTHER', '1')], initialGeneration);
      expect(notifications, 0);
      expect(session.generation, initialGeneration);
      expect(session.loginFingerprint, initialFingerprint);

      await session.acceptResponseCookies(
          [Cookie('SUB', 'sub-rotated')], initialGeneration);
      expect(session.loginFingerprint, isNot(initialFingerprint));
      expect(notifications, 1);
      expect(session.generation, initialGeneration);
      final rotatedFingerprint = session.loginFingerprint;
      expect(rotatedFingerprint, isNotNull);
      expect(rotatedFingerprint, isNot(initialFingerprint));
      expect(WebSession.fingerprint(backup.cookies), rotatedFingerprint);

      await store.bind(NotificationIdentity(
          uid: '1', fingerprint: rotatedFingerprint!, userAgent: 'agent'));
      final reader = NotificationUnreadReader(
          backup: backup,
          request: (_, __) async => {
                'ok': 1,
                'data': {'uid': '1', 'cmt': 2}
              });
      final counts = await reader.read((await store.read()).identity!);
      expect(counts.comments, 2);
    });
  });
}
