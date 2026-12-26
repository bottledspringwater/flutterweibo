import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/messages/chat_api.dart';
import 'package:flutterweibo/messages/notifications/notification_store.dart';
import 'package:flutterweibo/messages/notifications/notification_types.dart';
import 'package:flutterweibo/messages/notifications/notification_unread_reader.dart';
import 'package:flutterweibo/messages/unread_counts.dart';
import 'package:flutterweibo/session/native_http_client.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _dm = NotificationKind.direct, _group = NotificationKind.groups;

Future<NotificationStore> _store() async {
  final dir = await Directory.systemTemp.createTemp('audit-notices-');
  addTearDown(() => dir.delete(recursive: true));
  final store = NotificationStore(
      path: '${dir.path}/state.db', now: () => DateTime.utc(2026));
  addTearDown(store.close);
  await store.bind(const NotificationIdentity(
      uid: '42', fingerprint: 'fp', userAgent: 'agent'));
  await store.setEnabled(true);
  for (final id in await store.pendingCancellations()) {
    await store.cancelled(id);
  }
  return store;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
  });

  for (final (dm, groups) in [(2, 2), (5, 6), (4, 1), (3, 3), (1, 4)]) {
    for (final groupFirst in [false, true]) {
      for (final hidden in [false, true]) {
        test('mixed $dm/$groups, group first $groupFirst, hidden $hidden',
            () async {
          final store = await _store();
          if (hidden) await store.setHideDetails(true);
          final lease = (await store.acquire())!;
          await store.observe(lease, {_dm: 0, _group: 0}, notify: true);
          final totals = {_dm: dm, _group: groups};
          final chats = <ChatUnreadSummary>[
            for (final group in [groupFirst, !groupFirst])
              for (var i = 1; i <= (group ? groups : dm); i++)
                (
                  id: '$i',
                  group: group,
                  request: false,
                  title: 'Sender $i',
                  preview: 'Private',
                  unread: 1
                ),
          ];
          await store.observe(lease, totals,
              chatSummaries: chats, notify: true);
          final pending = await store.pending(lease);
          final individual = pending.where((n) => n.chatId != null);
          expect(individual.length, hidden ? 0 : 4);
          for (final kind in totals.keys) {
            final ids = individual
                .where((n) => n.kind == kind)
                .map((n) => n.chatId)
                .toSet();
            if (!hidden) expect(ids, contains('1'));
            final summaries =
                pending.where((n) => n.kind == kind && n.chatId == null);
            expect(summaries.map((n) => n.count),
                [if (ids.length < totals[kind]!) totals[kind]!]);
            for (var i = 1; i <= totals[kind]!; i++) {
              expect(ids.contains('$i') || summaries.isNotEmpty, isTrue);
            }
          }
          if (hidden)
            expect(
                pending.every(
                    (n) => n.senderTitle == null && n.messagePreview == null),
                isTrue);
          // Leave delivery unacknowledged and retry on a skipped inbox tick.
          await store.observe(lease, totals, notify: true);
          expect((await store.pending(lease)).map((n) => n.encode()),
              unorderedEquals(pending.map((n) => n.encode())));
        });
      }
    }
  }

  for (final group in [false, true]) {
    final kind = group ? _group : _dm;
    final key = group ? 'group:7' : 'dm:7';
    final raw =
        group ? const UnreadCounts(groups: 1) : const UnreadCounts(direct: 1);
    for (final signature in [null, key]) {
      test('$kind swaps senders at expiry with signature $signature', () async {
        final start = DateTime.utc(2026);
        const interval = Duration(minutes: 5);
        final baseline = NotificationInboxBaseline(
            lastRawDirect: raw.direct,
            lastRawGroups: raw.groups,
            directCounter: 0,
            groupsCounter: 0,
            lastInboxReadAtMs: start.millisecondsSinceEpoch,
            mutedSignature: signature);
        var calls = 0;
        Future<UnreadCounts> read(Duration elapsed, Set<String> muted) =>
            NotificationUnreadReader.supplementInbox(raw, {kind}, (_) async {
              calls++;
              return {
                'ok': 1,
                'data': [
                  {
                    'scheme': '/message/chat?${group ? 'gid' : 'uid'}=8',
                    'unread': 1
                  }
                ]
              };
            },
                baseline: baseline,
                now: start.add(elapsed),
                groupPollInterval: interval,
                mutedConversationKeys: muted);
        for (final elapsed in [
          Duration.zero,
          interval - const Duration(milliseconds: 1)
        ]) {
          final cached = await read(elapsed, {key});
          expect(cached.notificationCounters[kind], 0);
          expect(cached.mutedSignature, key);
          expect(cached.inboxFetched, isFalse);
        }
        expect(calls, 0);
        final refreshed = await read(interval, {key});
        expect(calls, 1);
        expect(refreshed.chatPreviews.single.id, '8');
        expect(refreshed.notificationCounters[kind], 1);
        expect(refreshed.mutedSignature, key);
        if (signature != null) {
          final changed = await read(Duration.zero, {});
          expect(changed.inboxFetched, isTrue);
          expect(changed.mutedSignature, '');
          expect(changed.notificationCounters[kind], 1);
          expect(calls, 2);
        }
      });
    }
  }

  test(
      'store preserves the successful mute signature through skips and failures',
      () async {
    final store = await _store();
    final lease = (await store.acquire())!;
    final sig =
        NotificationInboxBaseline.signatureForMutedKeys({'group:9', 'dm:7'});
    expect(sig, 'dm:7,group:9');
    await store.observe(lease, {_dm: 0},
        rawDirect: 1, chatSummaries: [], mutedSignature: sig, notify: false);
    final baseline = await store.inboxBaseline();
    expect(baseline.mutedSignature, sig);
    final cached = await NotificationUnreadReader.supplementInbox(
        const UnreadCounts(direct: 1), {_dm}, (_) => fail('unexpected poll'),
        baseline: baseline, mutedConversationKeys: {'dm:7', 'group:9'});
    expect(cached.direct, 0);
    final failed = await NotificationUnreadReader.supplementInbox(
        const UnreadCounts(direct: 1), {_dm}, (_) async => {'ok': 0},
        baseline: baseline, mutedConversationKeys: {'dm:8'});
    expect(failed.inboxFetched, isFalse);
    expect(failed.mutedSignature, isNull);
    await store.observe(lease, failed.notificationCounters, notify: false);
    expect((await store.inboxBaseline()).mutedSignature, sig);
    await store.observe(lease, {_dm: 1}, chatSummaries: [], notify: false);
    expect((await store.inboxBaseline()).mutedSignature, isNull);
  });

  group('native client', () {
    const channel = MethodChannel('audit/native_http');
    final url = Uri.https('example.org', '/write');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late NativeWeiboHttpClient client;
    late Completer<void> dispatched, reply;
    late List<MethodCall> calls;
    setUp(() {
      NativeWeiboHttpClient.debugReset();
      client = NativeWeiboHttpClient(channel: channel);
      calls = [];
      dispatched = Completer<void>();
      reply = Completer<void>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'request') {
          dispatched.complete();
          await reply.future;
          return {'statusCode': 200};
        }
        return null;
      });
    });
    tearDown(() {
      if (!reply.isCompleted) reply.complete();
      messenger.setMockMethodCallHandler(channel, null);
      NativeWeiboHttpClient.debugReset();
    });
    for (final force in [false, true]) {
      test('in-flight POST with force=$force', () async {
        final request = await client.postUrl(url);
        request.write('once');
        final response = request.close();
        await dispatched.future;
        client.close(force: force);
        if (force) {
          await expectLater(response, throwsA(isA<HttpException>()));
          expect(calls.map((c) => c.method), ['request', 'abort']);
          expect(calls.last.arguments['requestId'],
              calls.first.arguments['requestId']);
        } else {
          reply.complete();
          expect((await response).statusCode, 200);
          expect(calls.map((c) => c.method), ['request']);
        }
        await expectLater(client.getUrl(url), throwsStateError);
      });
    }
    test('force close during upload prevents dispatch', () async {
      final request = await client.postUrl(url);
      final stream = StreamController<List<int>>();
      final upload = request.addStream(stream.stream);
      final response = request.close();
      client.close(force: true);
      await expectLater(response, throwsA(isA<HttpException>()));
      await stream.close();
      await upload;
      await Future<void>.delayed(Duration.zero);
      expect(calls, isEmpty);
    });
  });
}
