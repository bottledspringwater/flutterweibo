import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/messages/unread_counts.dart';
import 'package:flutterweibo/messages/notifications/background_check_record.dart';
import 'package:flutterweibo/messages/notifications/notification_types.dart';
import 'package:flutterweibo/messages/notifications/notification_store.dart';
import 'package:flutterweibo/messages/notifications/notification_sync.dart';

class _Delivery implements NotificationDelivery {
  bool allowed = true, fail = false;
  Completer<void>? gate;
  final shown = <NotificationNotice>[], cancelled = <int>[];
  @override
  Future<bool> granted() async => allowed;
  @override
  Future<bool> requestPermission() async => allowed;
  @override
  Future<bool> sendTestNotification() async => false;
  @override
  Future<void> show(NotificationNotice notice) async {
    if (fail) throw const SocketException('unavailable');
    shown.add(notice);
    await gate?.future;
  }

  @override
  Future<void> cancel(int id) async {
    cancelled.add(id);
  }
}

void main() {
  late Directory dir;
  late NotificationStore store;
  late _Delivery delivery;
  late NotificationSync sync;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('notification-sync-');
    store = NotificationStore(path: '${dir.path}/notifications.db');
    delivery = _Delivery();
    sync = NotificationSync(store: store, delivery: delivery);
    await store.bind(const NotificationIdentity(
        uid: '1', fingerprint: 'fingerprint1', userAgent: 'agent'));
  });
  tearDown(() async {
    await store.close();
    await dir.delete(recursive: true);
  });
  Future<void> count(int value, {bool background = true}) =>
      sync.run(observed: UnreadCounts(comments: value), background: background);
  test(
      'category retirement invalidates an in-flight delivery even after re-enable',
      () async {
    await store.setEnabled(true);
    await count(0);
    delivery.gate = Completer<void>();
    final pending = count(1);
    while (delivery.shown.isEmpty) {
      await Future<void>.delayed(Duration.zero);
    }
    final notice = delivery.shown.single;
    await store.setCategories(
        {...NotificationKind.values}..remove(NotificationKind.comments));
    await store.setCategories({...NotificationKind.values});
    delivery.gate!.complete();
    await pending;
    expect(delivery.cancelled, contains(notice.id));
    expect(await store.takeTap(notice), false);
  });
  test('resuming during native delivery removes the foreground alert',
      () async {
    await store.setEnabled(true);
    await count(0);
    delivery.gate = Completer<void>();
    final pending = count(1);
    while (delivery.shown.isEmpty) {
      await Future<void>.delayed(Duration.zero);
    }
    await store.foreground(true);
    delivery.gate!.complete();
    await pending;
    expect(delivery.cancelled, contains(delivery.shown.single.id));
  });
  test('old foreground counts cannot enter a new owner or notification epoch',
      () async {
    await store.setEnabled(true);
    final expected = await store.read();
    await store.bind(const NotificationIdentity(
        uid: '2', fingerprint: 'fp2', userAgent: 'a'));
    await sync.run(
        observed: const UnreadCounts(comments: 99),
        expected: expected,
        background: false);
    await sync.run(observed: const UnreadCounts(comments: 1));
    expect(delivery.shown, isEmpty);
    await sync.run(observed: const UnreadCounts(comments: 2));
    expect(delivery.shown.single.count, 2);
    final second = await store.read();
    await store.setEnabled(false);
    await store.setEnabled(true);
    await sync.run(
        observed: const UnreadCounts(comments: 99),
        expected: second,
        background: false);
    await sync.run(observed: const UnreadCounts(comments: 1));
    expect(delivery.shown, hasLength(1));
  });
  test(
      'first enable is quiet, increases notify once, decreases reset, and reopen keeps baseline',
      () async {
    await store.setEnabled(true);
    await count(5);
    expect(delivery.shown, isEmpty);
    await count(7);
    await count(7);
    expect(delivery.shown.single.count, 7);
    await count(0);
    await count(1);
    expect(delivery.shown, hasLength(2));
    final id = delivery.shown.last.id;
    expect(delivery.shown.first.id, id);
    await store.close();
    store = NotificationStore(path: '${dir.path}/notifications.db');
    sync = NotificationSync(store: store, delivery: delivery);
    await count(1);
    expect(delivery.shown, hasLength(2));
    await count(2, background: false);
    await count(2);
    expect(delivery.shown, hasLength(2));
  });
  test(
      'disabled checks do no network work and missing counters do not become zero',
      () async {
    var reads = 0;
    await sync.run(load: (_) async {
      reads++;
      return const UnreadCounts(comments: 1);
    });
    expect(reads, 0);
    await store.setEnabled(true);
    await count(5);
    await sync.run(observed: const UnreadCounts());
    await count(5);
    expect(delivery.shown, isEmpty);
    await store.setCategories({NotificationKind.likes});
    await count(6);
    expect(delivery.shown, isEmpty);
  });
  test(
      'permission rejection is quiet and failed delivery retries the same durable notice',
      () async {
    await store.setEnabled(true);
    delivery.allowed = false;
    await count(2);
    await count(3);
    delivery.allowed = true;
    await count(3);
    expect(delivery.shown, isEmpty);
    delivery.fail = true;
    await count(4);
    expect(delivery.shown, isEmpty);
    delivery.fail = false;
    await count(4);
    await count(4);
    expect(delivery.shown.single.count, 4);
  });
  test(
      'a shared database lease prevents two engines from polling and delivering twice',
      () async {
    await store.setEnabled(true);
    await count(0);
    final started = Completer<void>(), gate = Completer<void>();
    final other = NotificationStore(path: '${dir.path}/notifications.db');
    addTearDown(other.close);
    final pending = sync.run(load: (_) async {
      started.complete();
      await gate.future;
      return const UnreadCounts(comments: 1);
    });
    await started.future;
    var reads = 0;
    await NotificationSync(store: other, delivery: delivery).run(
        load: (_) async {
      reads++;
      return const UnreadCounts(comments: 1);
    });
    expect(reads, 0);
    gate.complete();
    await pending;
    expect(delivery.shown, hasLength(1));
  });
  test(
      'a decrease discards a failed older alert instead of posting stale unread counts',
      () async {
    await store.setEnabled(true);
    await count(1);
    delivery.fail = true;
    await count(5);
    delivery.fail = false;
    await count(3);
    expect(delivery.shown, isEmpty);
    await count(4);
    expect(delivery.shown.single.count, 4);
  });
  test(
      'owner change or disable invalidates a pending result without changing credentials',
      () async {
    await store.setEnabled(true);
    await count(0);
    final gate = Completer<UnreadCounts>(), started = Completer<void>();
    final pending = sync.run(load: (_) async {
      started.complete();
      return gate.future;
    });
    await started.future;
    await store.bind(const NotificationIdentity(
        uid: '2', fingerprint: 'fingerprint2', userAgent: 'agent'));
    gate.complete(const UnreadCounts(comments: 9));
    await pending;
    expect(delivery.shown, isEmpty);
    expect((await store.read()).identity!.uid, '2');
    await store.setEnabled(false);
    await count(10);
    expect(delivery.shown, isEmpty);
  });
  test(
      'a delayed platform post from a disabled epoch is cancelled using its own id',
      () async {
    await store.setEnabled(true);
    await count(0);
    delivery.gate = Completer<void>();
    final pending = count(1);
    for (var i = 0; i < 100 && delivery.shown.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    final old = delivery.shown.single;
    await store.setEnabled(false);
    await store.setEnabled(true);
    delivery.gate!.complete();
    await pending;
    expect(delivery.cancelled, contains(old.id));
    expect((await store.read()).epoch, isNot(old.epoch));
  });
  test(
      'direct and nullable group counters are read without fetching conversations',
      () async {
    final seen = <Uri>[];
    final counts = await UnreadCounts.fetch((uri) async {
      seen.add(uri);
      return {
        'ok': 1,
        'data': {'uid': '1', 'dm': 3, 'group': null, 'mention_status': 2}
      };
    }, '1');
    expect(counts.direct, 3);
    expect(counts.groups, isNull);
    expect(counts.notificationCounters[NotificationKind.mentions], isNull);
    expect(seen.single.path, '/api/remind/unread');
  });

  test(
      'concurrent NotificationStore connections tolerate interleaved writes without database locked failures',
      () async {
    final second = NotificationStore(path: '${dir.path}/notifications.db');
    addTearDown(second.close);
    await store.setEnabled(true);
    await Future.wait([
      store.foreground(true),
      second.pendingCancellations(),
      (() async {
        final handle = await second.beginBackgroundCheck(
            version: '1.17', build: '20');
        await second.finishBackgroundCheck(
            handle,
            BackgroundCheckState.checked,
            BackgroundCheckReason.none,
            const BackgroundCheckProgress(readSucceeded: true, persisted: true));
      })(),
      store.bind(const NotificationIdentity(
          uid: '1', fingerprint: 'fingerprint1', userAgent: 'agent')),
      second.backgroundChecks(),
      store.read(),
    ]);
    expect((await store.read()).enabled, isTrue);
    expect((await second.backgroundChecks()), isNotEmpty);
  });
}
