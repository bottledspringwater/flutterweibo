import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/messages/unread_counts.dart';
import 'package:flutterweibo/messages/notifications/notification_types.dart';
import 'package:flutterweibo/messages/notifications/notification_store.dart';
import 'package:flutterweibo/messages/notifications/notification_runtime.dart';
import 'package:flutterweibo/messages/notifications/notification_scheduler.dart';

class TestDelivery implements NotificationDelivery {
  int requests = 0;
  bool failCancel = false;
  final cancelled = <int>[];
  final shown = <NotificationNotice>[];
  @override
  Future<bool> granted() async => true;
  @override
  Future<bool> requestPermission() async {
    requests++;
    return true;
  }

  @override
  Future<bool> sendTestNotification() async => false;
  @override
  Future<void> show(NotificationNotice notice) async {
    shown.add(notice);
  }

  @override
  Future<void> cancel(int id) async {
    if (failCancel) throw StateError('Native temporarily unavailable');
    cancelled.add(id);
  }
}

class TestScheduler implements NotificationScheduler {
  final states = <NotificationPreferences>[];
  @override
  Future<void> initialize() async {}
  @override
  Future<void> reconcile(NotificationPreferences prefs) async {
    states.add(prefs);
  }
}

void main() {
  group('settings baseline', () {
    const owner =
        NotificationIdentity(uid: '1', fingerprint: 'fp', userAgent: 'a');
    late Directory dir;
    late NotificationStore store;
    late TestDelivery delivery;
    late NotificationRuntime runtime;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('notification-baseline-');
      store = NotificationStore(path: '${dir.path}/state.db');
      delivery = TestDelivery();
      runtime = NotificationRuntime(
          store: store, delivery: delivery, scheduler: TestScheduler());
      await runtime.bindVerifiedOwner(owner);
    });

    tearDown(() async {
      await runtime.dispose();
      await dir.delete(recursive: true);
    });

    test('mark-read baseline supersedes an in-flight stale background read',
        () async {
      await runtime.settings.setEnabled(true);
      final loaded = Completer<void>();
      final stale = Completer<UnreadCounts>();
      final background = runtime.sync.run(load: (_) {
        loaded.complete();
        return stale.future;
      });
      await loaded.future;
      await runtime.observeForeground(
          const UnreadCounts(comments: 0, mentions: 0, likes: 0),
          uid: owner.uid,
          fingerprint: owner.fingerprint,
          afterMarkRead: true);
      await runtime.setForeground(false);
      stale.complete(const UnreadCounts(comments: 5, mentions: 5, likes: 5));
      await background;
      expect(delivery.shown, isEmpty);
      await runtime.sync.run(
          observed: const UnreadCounts(comments: 0, mentions: 0, likes: 0));
      expect(delivery.shown, isEmpty);
      await runtime.sync.run(observed: const UnreadCounts(comments: 1));
      expect(delivery.shown.single.count, 1);
    });

    for (final addCategory in [false, true]) {
      test(
          'first background increase notifies after ${addCategory ? 'adding a category' : 'enabling'}',
          () async {
        if (addCategory) {
          await runtime.settings.setKind(NotificationKind.comments, false);
          await runtime.settings.setEnabled(true);
        }
        var reads = 0;
        runtime.loadForegroundBaseline = (identity) async {
          reads++;
          expect(identity.uid, owner.uid);
          expect(identity.fingerprint, owner.fingerprint);
          return (
            counts: const UnreadCounts(comments: 4),
            isCurrent: () => true
          );
        };
        if (addCategory) {
          await runtime.settings.setKind(NotificationKind.comments, true);
        } else {
          await runtime.settings.setEnabled(true);
        }
        expect(reads, 1);
        expect(delivery.shown, isEmpty);
        expect(await store.backgroundChecks(), isEmpty);
        await runtime.setForeground(false);
        final result =
            await runtime.sync.run(observed: const UnreadCounts(comments: 5));
        expect(result.progress.notificationsSubmitted, 1);
        expect(delivery.shown.single.count, 5);
      });
    }

    for (final stale in ['account', 'session', 'epoch', 'foreground']) {
      test('rejects baseline after $stale changes during unread fetch',
          () async {
        final started = Completer<void>();
        final response = Completer<void>();
        var sessionCurrent = true;
        runtime.loadForegroundBaseline = (_) async {
          started.complete();
          await response.future;
          return (
            counts: const UnreadCounts(comments: 1),
            isCurrent: () => sessionCurrent
          );
        };
        final enabling = runtime.settings.setEnabled(true);
        await started.future.timeout(const Duration(seconds: 1));
        switch (stale) {
          case 'account':
            await runtime.bindVerifiedOwner(const NotificationIdentity(
                uid: '2', fingerprint: 'fp2', userAgent: 'a'));
          case 'session':
            sessionCurrent = false;
          case 'epoch':
            await store.setCategories({NotificationKind.comments});
          case 'foreground':
            await runtime.setForeground(false);
        }
        response.complete();
        await enabling;
        await runtime.setForeground(false);
        expect(
            (await runtime.sync.run(observed: const UnreadCounts(comments: 2)))
                .progress
                .notificationsSubmitted,
            0);
        expect(
            (await runtime.sync.run(observed: const UnreadCounts(comments: 3)))
                .progress
                .notificationsSubmitted,
            1);
      });
    }

    test('a failed foreground unread request keeps the toggle enabled',
        () async {
      runtime.loadForegroundBaseline =
          (_) async => throw const SocketException('Unavailable');
      await runtime.settings.setEnabled(true);
      expect(runtime.settings.preferences!.enabled, isTrue);
      expect(delivery.shown, isEmpty);
    });

    test(
        'enable completes after permission but waits for resume to read unread',
        () async {
      var reads = 0;
      runtime.loadForegroundBaseline = (_) async {
        reads++;
        return (counts: const UnreadCounts(comments: 4), isCurrent: () => true);
      };
      await runtime.setForeground(false);
      await runtime.settings.setEnabled(true);
      expect(reads, 0);
      await runtime.setForeground(true);
      expect(reads, 1);
      await runtime.setForeground(false);
      expect(
          (await runtime.sync.run(observed: const UnreadCounts(comments: 5)))
              .progress
              .notificationsSubmitted,
          1);
    });

    test('an unread refresh started before enable cannot replace the baseline',
        () async {
      final oldEpoch = (await store.read()).epoch;
      runtime.loadForegroundBaseline = (_) async =>
          (counts: const UnreadCounts(comments: 4), isCurrent: () => true);
      await runtime.settings.setEnabled(true);
      await runtime.observeForeground(const UnreadCounts(comments: 99),
          uid: owner.uid,
          fingerprint: owner.fingerprint,
          expectedEpoch: oldEpoch);
      await runtime.setForeground(false);
      expect(
          (await runtime.sync.run(observed: const UnreadCounts(comments: 5)))
              .progress
              .notificationsSubmitted,
          1);
    });
  });

  test('failed cancellations survive a logout and retry after reopen',
      () async {
    final dir = await Directory.systemTemp.createTemp('notification-retired-');
    final path = '${dir.path}/state.db';
    final store = NotificationStore(path: path), delivery = TestDelivery();
    final runtime = NotificationRuntime(
        store: store, delivery: delivery, scheduler: TestScheduler());
    await runtime.bindVerifiedOwner(const NotificationIdentity(
        uid: '1', fingerprint: 'fp', userAgent: 'a'));
    await runtime.settings.setEnabled(true);
    final old = await store.read();
    delivery.failCancel = true;
    await runtime.suspend();
    expect(await store.pendingCancellations(), containsAll(old.ids));
    await runtime.dispose();
    final reopened = NotificationStore(path: path);
    final next = NotificationRuntime(
        store: reopened, delivery: TestDelivery(), scheduler: TestScheduler());
    await next.initialize();
    expect(await reopened.pendingCancellations(), isEmpty);
    await next.dispose();
    await dir.delete(recursive: true);
  });
  test('failed database open can recover without restarting the app', () async {
    final dir = await Directory.systemTemp.createTemp('notification-open-');
    final blocker = File('${dir.path}/blocked');
    await blocker.writeAsString('temporary');
    final store = NotificationStore(path: '${blocker.path}/state.db');
    await expectLater(store.read(), throwsA(anything));
    await blocker.delete();
    expect((await store.read()).enabled, false);
    await store.close();
    await dir.delete(recursive: true);
  });

  test('lifecycle changes never replay stale foreground counters', () async {
    final dir = await Directory.systemTemp.createTemp('notification-resume-');
    final store = NotificationStore(path: '${dir.path}/state.db');
    final delivery = TestDelivery();
    final runtime = NotificationRuntime(
        store: store, delivery: delivery, scheduler: TestScheduler());
    addTearDown(() async {
      await runtime.dispose();
      await dir.delete(recursive: true);
    });
    await runtime.initialize();
    await runtime.bindVerifiedOwner(const NotificationIdentity(
        uid: '1', fingerprint: 'fp', userAgent: 'a'));
    await runtime.settings.setEnabled(true);
    await runtime.observeForeground(const UnreadCounts(comments: 1),
        uid: '1', fingerprint: 'fp');
    await runtime.setForeground(false);
    await runtime.sync.run(observed: const UnreadCounts(comments: 2));
    expect(delivery.shown, hasLength(1));
    await runtime.setForeground(true);
    await runtime.setForeground(false);
    await runtime.sync.run(observed: const UnreadCounts(comments: 2));
    expect(delivery.shown, hasLength(1));
  });

  test('logout invalidates persisted owner even when plugin startup fails',
      () async {
    final dir = await Directory.systemTemp.createTemp('notification-logout-');
    final store = NotificationStore(path: '${dir.path}/state.db');
    await store.bind(const NotificationIdentity(
        uid: '1', fingerprint: 'fp', userAgent: 'a'));
    await store.setEnabled(true);
    final old = await store.read();
    final runtime = NotificationRuntime(
        store: store, delivery: TestDelivery(), scheduler: _BrokenSchedule());
    addTearDown(() async {
      await runtime.dispose();
      await dir.delete(recursive: true);
    });
    await runtime.suspend();
    final prefs = await store.read();
    expect(prefs.identity, isNull);
    expect(prefs.epoch, isNot(old.epoch));
  });

  test(
      'initialization is opt-in, foreground baseline is quiet and cold/warm taps open once for verified owner only',
      () async {
    final dir = await Directory.systemTemp.createTemp('notification-runtime-');
    final store = NotificationStore(path: '${dir.path}/state.db'),
        delivery = TestDelivery(),
        scheduler = TestScheduler();
    final runtime = NotificationRuntime(
        store: store, delivery: delivery, scheduler: scheduler);
    addTearDown(() async {
      await runtime.dispose();
      await dir.delete(recursive: true);
    });
    await runtime.initialize();
    expect(delivery.requests, 0);
    expect(scheduler.states.last.enabled, false);
    await runtime.bindVerifiedOwner(const NotificationIdentity(
        uid: '1', fingerprint: 'fp1', userAgent: 'agent'));
    await runtime.observeForeground(const UnreadCounts(comments: 2),
        uid: '1', fingerprint: 'fp1');
    await runtime.settings.setEnabled(true);
    final prefs = await store.read();
    expect(scheduler.states.last.enabled, true);
    final notice = NotificationNotice(
        epoch: prefs.epoch,
        kind: NotificationKind.comments,
        id: prefs.idBase,
        count: 3,
        version: 12);
    runtime.queueTap(NotificationTap.parse(notice.encode())!);
    expect(await runtime.takeTap(verifiedUid: '1', verifiedFingerprint: 'fp1'),
        isNotNull);
    runtime.queueTap(NotificationTap.parse(notice.encode())!);
    expect(await runtime.takeTap(verifiedUid: '1', verifiedFingerprint: 'fp1'),
        isNull);
    runtime.queueTap(
        NotificationTap(prefs.epoch, NotificationKind.likes, version: 13));
    expect(await runtime.takeTap(verifiedUid: '2', verifiedFingerprint: 'fp2'),
        isNull);
    await runtime.suspend();
    expect(scheduler.states.last.identity, isNull);
    expect(delivery.cancelled, contains(notice.id));
  });
}

class _BrokenSchedule extends TestScheduler {
  @override
  Future<void> reconcile(NotificationPreferences prefs) async =>
      throw StateError('Unavailable');
}
