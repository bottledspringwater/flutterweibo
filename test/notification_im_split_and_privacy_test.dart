import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/l10n/app_localizations_en.dart';
import 'package:flutterweibo/messages/chat/chat_conversation_prefs.dart';
import 'package:flutterweibo/messages/chat_api.dart';
import 'package:flutterweibo/messages/notifications/notification_platform.dart';
import 'package:flutterweibo/messages/notifications/notification_runtime.dart';
import 'package:flutterweibo/messages/notifications/notification_settings.dart';
import 'package:flutterweibo/messages/notifications/notification_settings_page.dart';
import 'package:flutterweibo/messages/notifications/notification_store.dart';
import 'package:flutterweibo/messages/notifications/notification_sync.dart';
import 'package:flutterweibo/messages/notifications/notification_types.dart';
import 'package:flutterweibo/messages/notifications/notification_unread_reader.dart';
import 'package:flutterweibo/messages/unread_counts.dart';
import 'package:flutterweibo/settings/app_preferences_store.dart';
import 'package:flutterweibo/ui/app_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'notification_runtime_test.dart' show TestDelivery, TestScheduler;

const _owner =
    NotificationIdentity(uid: '42', fingerprint: 'fp', userAgent: 'agent');
const _epoch = '0123456789abcdef0123456789abcdef';
const _dm = NotificationKind.direct, _group = NotificationKind.groups;
const _chats = {_dm, _group};

const _inbox = {
  'ok': 1,
  'data': {
    'data': [
      {
        'scheme': '/message/chat?uid=7',
        'user': {'screen_name': 'Ada'},
        'text': '<b>Hello</b>',
        'unread': '3'
      },
      {
        'scheme': 'https://m.weibo.cn/message/chat?gid=7',
        'title': 'Team',
        'text': 'Lunch',
        'unread': 4
      },
      {
        'scheme': '/message/chat?uid=8&unfollowing=1',
        'title': 'Lee',
        'text': 'Hi',
        'unread': 2
      },
      {'scheme': '/message/chat?gid=9', 'unread': 0},
      {'scheme': '/message/chat?uid=bad', 'unread': 99},
      {'scheme': 'https://example.org/message/chat?gid=1', 'unread': 99},
    ]
  }
};
const _ada = (
  id: '7',
  group: false,
  request: false,
  title: 'Ada',
  preview: 'Hello',
  unread: 3
);
const _team = (
  id: '7',
  group: true,
  request: false,
  title: 'Team',
  preview: 'Lunch',
  unread: 4
);
const _request = (
  id: '8',
  group: false,
  request: true,
  title: 'Lee',
  preview: 'Hi',
  unread: 2
);

ChatUnreadSummary _chat(int id, int count, {bool group = false}) => (
      id: '$id',
      group: group,
      request: false,
      title: 'Sender $id',
      preview: 'Text $id',
      unread: count
    );

Future<Directory> _temp() async {
  final dir = await Directory.systemTemp.createTemp('notification-split-');
  addTearDown(() async {
    await dir.delete(recursive: true);
  });
  return dir;
}

Future<NotificationStore> _store() async {
  final dir = await _temp();
  final store = NotificationStore(
      path: '${dir.path}/state.db', now: () => DateTime.utc(2026));
  addTearDown(store.close);
  await store.bind(_owner);
  await store.setEnabled(true);
  for (final id in await store.pendingCancellations()) {
    await store.cancelled(id);
  }
  return store;
}

Future<List<NotificationNotice>> _observe(NotificationStore store,
    NotificationLease lease, List<ChatUnreadSummary> chats) async {
  int total(bool group) => chats
      .where((c) => c.group == group)
      .fold<int>(0, (sum, c) => sum + c.unread);
  expect(
      await store.observe(lease, {_dm: total(false), _group: total(true)},
          chatSummaries: chats, notify: true),
      isTrue);
  return store.pending(lease);
}

class _UnavailableDelivery extends TestDelivery {
  @override
  Future<void> show(NotificationNotice notice) async {
    shown.add(notice);
    throw StateError('unavailable');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
  });

  test(
      'showing details clears poll metadata and a new epoch also clears counters',
      () async {
    final store = await _store();
    final lease = (await store.acquire())!;
    await _observe(store, lease, [_ada, _team]);
    await store.setHideDetails(true);
    expect((await store.inboxBaseline()).lastInboxReadAtMs, greaterThan(0));
    await store.setHideDetails(false);
    final reset = await store.inboxBaseline();
    expect((reset.lastInboxReadAtMs, reset.lastRawDirect, reset.lastRawGroups),
        (0, null, null));
    expect((reset.directCounter, reset.groupsCounter), (3, 4));
    await _observe(store, lease, [_ada, _team]);
    await store.setCategories({_dm});
    final next = await store.inboxBaseline();
    expect((next.lastInboxReadAtMs, next.lastRawDirect, next.lastRawGroups),
        (0, null, null));
    expect((next.directCounter, next.groupsCounter), (null, null));
  });

  test('unchanged muted raw DMs stay filtered until the raw count changes',
      () async {
    final store = await _store();
    final delivery = TestDelivery();
    final sync = NotificationSync(store: store, delivery: delivery);
    var calls = 0;
    Future<void> tick(int dm) async {
      final counts = await NotificationUnreadReader.supplementInbox(
          UnreadCounts(direct: dm), {_dm}, (_) async {
        calls++;
        return {
          'ok': 1,
          'data': [
            {'scheme': '/message/chat?uid=7', 'unread': dm}
          ]
        };
      },
          mutedConversationKeys: {'dm:7'},
          baseline: await store.inboxBaseline());
      expect(counts.direct, 0);
      await sync.run(observed: counts);
      expect((await store.inboxBaseline()).lastRawDirect, dm);
      expect(delivery.shown, isEmpty);
    }

    await tick(5);
    await tick(5);
    expect(calls, 1);
    await tick(6);
    expect(calls, 2);
  });

  test('failed split retries on a skipped tick until its kind clears',
      () async {
    final delivery = _UnavailableDelivery();
    final sync = NotificationSync(store: await _store(), delivery: delivery);
    await sync.run(observed: const UnreadCounts(direct: 0));
    await sync.run(
        observed: const UnreadCounts(direct: 3).withChatPreviews([_ada]));
    final first = delivery.shown.single;
    expect(first.chatId, '7');
    await sync.run(observed: const UnreadCounts(direct: 3));
    expect(delivery.shown.map((n) => n.encode()),
        [first.encode(), first.encode()]);
    await sync.run(observed: const UnreadCounts(direct: 0));
    expect(delivery.shown, hasLength(2));
  });

  test('DM 2 to 0 to 2 fetches again and resets conversation counters',
      () async {
    final store = await _store();
    final delivery = TestDelivery();
    final sync = NotificationSync(store: store, delivery: delivery);
    final calls = <int>[];
    for (final dm in [2, 0, 2]) {
      final counts = await NotificationUnreadReader.supplementInbox(
          UnreadCounts(direct: dm), {_dm}, (_) async {
        calls.add(dm);
        return {
          'ok': 1,
          'data': [
            {'scheme': '/message/chat?uid=7', 'unread': dm}
          ]
        };
      }, baseline: await store.inboxBaseline());
      await sync.run(observed: counts);
    }
    expect(calls, [2, 2]);
    expect(delivery.shown.single.chatId, '7');
  });

  test(
      'inbox separates same-ID chats, includes requests in DMs and filters by kind',
      () {
    expect(ChatApi.parseInboxUnreadSummaries(_inbox), [_ada, _team, _request]);
    expect(ChatApi.parseInboxUnreadTotals(_inbox), (direct: 5, groups: 4));
    const muted = {'dm:7', 'dm:8'};
    expect(
        ChatApi.parseInboxUnreadSummaries(_inbox, mutedConversationKeys: muted),
        [_team]);
    expect(ChatApi.parseInboxUnreadTotals(_inbox, mutedConversationKeys: muted),
        (direct: 0, groups: 4));
    expect(
        ChatApi.parseInboxUnreadSummaries(_inbox,
            mutedConversationKeys: {'group:7'}),
        [_ada, _request]);
    expect(
        ChatApi.parseInboxUnreadTotals(_inbox,
            mutedConversationKeys: {'group:7'}),
        (direct: 5, groups: 0));
  });

  test(
      'page one subtracts muted counts while retaining off-page totals and visible previews',
      () async {
    final dir = await _temp();
    final prefs = AppPreferencesStore()
      ..configureForTest(directory: () async => dir);
    final chats = ChatConversationPrefs(_owner.uid, store: prefs);
    addTearDown(chats.dispose);
    for (final group in [false, true]) {
      await chats.setMuted(group: group, id: '7', muted: true);
    }
    final muted = await ChatConversationPrefs.readMutedKeysForUid(_owner.uid,
        store: prefs);
    expect(muted, unorderedEquals(['dm:7', 'group:7']));
    final counts = await NotificationUnreadReader.supplementInbox(
        const UnreadCounts(direct: 8, groups: 6, likes: 9), _chats,
        (uri) async {
      expect(uri.toString(), 'https://m.weibo.cn/message/msglist?page=1');
      return _inbox;
    }, onlyMissingDirect: true, mutedConversationKeys: muted);
    expect((counts.direct, counts.groups, counts.likes), (5, 2, 9));
    expect(counts.chatPreviews, [_request]);
  });

  test(
      'muted DMs, requests and groups cannot trigger aggregate or split delivery',
      () async {
    final delivery = TestDelivery();
    final sync = NotificationSync(store: await _store(), delivery: delivery);
    await sync.run(observed: const UnreadCounts(direct: 0, groups: 0));
    final raw = await UnreadCounts.fetch((uri) async {
      expect(uri.path, '/api/remind/unread');
      return {
        'ok': 1,
        'data': {'uid': _owner.uid, 'dm': 3, 'msgbox': 2, 'group': 4}
      };
    }, _owner.uid);
    expect((raw.direct, raw.groups), (5, 4));
    const muted = {'dm:7', 'dm:8', 'group:7'};
    final filtered = await NotificationUnreadReader.supplementInbox(
        raw, _chats, (_) async => _inbox,
        mutedConversationKeys: muted);
    expect((filtered.direct, filtered.groups), (0, 0));
    expect(filtered.chatPreviews, isEmpty);
    expect((await sync.run(observed: filtered)).progress.persisted, isTrue);
    expect(delivery.shown, isEmpty);
    final invalid = await NotificationUnreadReader.supplementInbox(
        raw, _chats, (_) async => {'ok': 0},
        mutedConversationKeys: muted);
    expect((invalid.direct, invalid.groups), (null, null));
    expect(invalid.chatPreviews, isEmpty);
  });

  test(
      'v4 outbox survives v5 upgrade with empty detail fields and working chat tables',
      () async {
    final path = '${(await _temp()).path}/legacy.db';
    final db = await databaseFactory.openDatabase(path,
        options: OpenDatabaseOptions(
            version: 4,
            onCreate: (db, _) async {
              await db.execute(
                  'CREATE TABLE config(id INTEGER PRIMARY KEY,json TEXT NOT NULL,lease TEXT,expires INTEGER NOT NULL DEFAULT 0)');
              await db.execute(
                  'CREATE TABLE counters(kind TEXT PRIMARY KEY,count INTEGER NOT NULL)');
              await db.execute('CREATE TABLE retired(id INTEGER PRIMARY KEY)');
              await db.execute(
                  'CREATE TABLE outbox(id INTEGER PRIMARY KEY,epoch TEXT NOT NULL,kind TEXT NOT NULL,count INTEGER NOT NULL,version INTEGER NOT NULL)');
              final config = const NotificationPreferences(
                      epoch: _epoch,
                      idBase: 100,
                      identity: _owner,
                      enabled: true)
                  .toJson()
                ..remove('hideDetails');
              await db.insert('config', {'id': 1, 'json': jsonEncode(config)});
              for (final kind in [
                NotificationKind.comments,
                NotificationKind.likes
              ]) {
                await db.insert('outbox', {
                  'id': 100 + kind.index,
                  'epoch': _epoch,
                  'kind': kind.name,
                  'count': 6 + kind.index,
                  'version': 11 + kind.index
                });
              }
            }));
    await db.close();
    final store = NotificationStore(path: path);
    addTearDown(store.close);
    final lease = (await store.acquire())!;
    expect(lease.preferences.hideDetails, isFalse);
    final rows = await store.pending(lease);
    expect(
        rows.map((n) => (n.id, n.epoch, n.kind, n.count, n.version)),
        unorderedEquals([
          (100, _epoch, NotificationKind.comments, 6, 11),
          (101, _epoch, NotificationKind.likes, 7, 12)
        ]));
    for (final n in rows) {
      expect((n.chatId, n.isRequest, n.senderTitle, n.messagePreview),
          (null, false, null, null));
      await store.acknowledge(n);
    }
    expect(await _observe(store, lease, []), isEmpty);
    expect((await _observe(store, lease, [_request])).single.chatId, '8');
    await store.close();
    final upgraded = await databaseFactory.openDatabase(path);
    addTearDown(upgraded.close);
    expect(await upgraded.getVersion(), 5);
  });

  test(
      'baseline is silent, mixed splits have distinct stable IDs and shrink independently',
      () async {
    final store = await _store();
    final lease = (await store.acquire())!;
    final baseline = [_chat(7, 1), _chat(7, 1, group: true)];
    expect(await _observe(store, lease, baseline), isEmpty);
    expect(await _observe(store, lease, baseline), isEmpty);
    final notices = await _observe(store, lease, [_ada, _team, _request]);
    expect(
        notices.map((n) => (
              n.kind,
              n.chatId,
              n.count,
              n.isRequest,
              n.senderTitle,
              n.messagePreview
            )),
        unorderedEquals([
          (_dm, '7', 3, false, 'Ada', 'Hello'),
          (_group, '7', 4, false, 'Team', 'Lunch'),
          (_dm, '8', 2, true, 'Lee', 'Hi')
        ]));
    expect(notices.map((n) => n.id).toSet(), hasLength(3));
    final dmId = notices.singleWhere((n) => n.kind == _dm && !n.isRequest).id;
    final groupId = notices.singleWhere((n) => n.kind == _group).id;
    final remaining = await _observe(store, lease, [_chat(7, 2), _team]);
    expect(remaining.single.id, groupId);
    expect(await _observe(store, lease, []), isEmpty);
    expect((await _observe(store, lease, [_ada])).single.id, dmId);
  });

  for (final kind in _chats) {
    for (final size in [4, 5]) {
      test(
          '$kind splits at most four of $size increases and aggregates overflow',
          () async {
        final store = await _store();
        final lease = (await store.acquire())!;
        expect(await _observe(store, lease, []), isEmpty);
        final chats = [
          for (var i = 1; i <= size; i++) _chat(i, 2, group: kind == _group)
        ];
        final notices = await _observe(store, lease, chats);
        expect(notices.map((n) => n.kind), everyElement(kind));
        final splits = notices.where((n) => n.chatId != null);
        expect(splits, hasLength(4));
        expect(splits.map((n) => n.chatId).toSet(), hasLength(4));
        final aggregate = notices.where((n) => n.chatId == null);
        if (size == 4) {
          expect(aggregate, isEmpty);
        } else {
          expect(aggregate.single.count, 10);
          expect(aggregate.single.id, lease.preferences.idBase + kind.index);
        }
        for (final n in notices) {
          await store.acknowledge(n);
        }
        expect(await _observe(store, lease, chats), isEmpty);
      });
    }
  }

  test(
      'mixed overflow keeps both chat kinds represented and aggregates each total',
      () async {
    final store = await _store();
    final lease = (await store.acquire())!;
    await _observe(store, lease, []);
    final notices = await _observe(store, lease, [
      for (var i = 1; i <= 5; i++) _chat(i, 1),
      for (var i = 1; i <= 6; i++) _chat(i, 2, group: true),
    ]);
    for (final kind in _chats) {
      final batch = notices.where((n) => n.kind == kind);
      final split = batch.where((n) => n.chatId != null);
      expect(split.length, inInclusiveRange(1, 4));
      expect(split.map((n) => n.chatId).toSet(), hasLength(split.length));
      final summary = batch.singleWhere((n) => n.chatId == null);
      expect(summary.count, kind == _dm ? 5 : 12);
      expect((summary.senderTitle, summary.messagePreview), (null, null));
    }
  });

  test(
      'hiding details retires delivered and pending split IDs without resetting baseline or epoch',
      () async {
    final store = await _store();
    final lease = (await store.acquire())!;
    await _observe(store, lease, []);
    final notices = await _observe(store, lease, [_request, _team]);
    expect(notices, hasLength(2));
    await store.acknowledge(notices.first);
    final prefs = lease.preferences;
    await store.setHideDetails(true);
    expect((await store.read()).epoch, prefs.epoch);
    expect(await store.pending(lease), isEmpty);
    expect(
        await store.pendingCancellations(),
        unorderedEquals([
          ...notices.map((n) => n.id),
          prefs.idBase + NotificationKind.comments.index,
          prefs.idBase + NotificationKind.mentions.index
        ]));
    expect(await store.active(lease, background: true), isFalse);
    await store.release(lease);
    final next = (await store.acquire())!;
    expect(next.preferences.hideDetails, isTrue);
    final hidden =
        await _observe(store, next, [_chat(8, 3), _chat(7, 5, group: true)]);
    expect(hidden.map((n) => (n.kind, n.count)),
        unorderedEquals([(_dm, 3), (_group, 5)]));
    for (final n in hidden) {
      expect((n.chatId, n.senderTitle, n.messagePreview, n.isRequest),
          (null, null, null, false));
    }
  });

  for (final mode in ['visible', 'failed', 'hidden']) {
    test('comments and mentions keep category delivery with $mode snippets',
        () async {
      final store = await _store();
      await store.setHideDetails(mode == 'hidden');
      final delivery = TestDelivery();
      final sync = NotificationSync(store: store, delivery: delivery);
      final calls = <(String, NotificationKind)>[];
      Future<void> poll(int count) async {
        await sync.run(
            observed: UnreadCounts(
                comments: count, mentions: count + 1, likes: count),
            loadSnippet: (identity, kind) async {
              calls.add((identity.uid, kind));
              if (mode == 'failed') throw StateError('Unavailable');
              return (title: 'From ${kind.name}', body: 'Body ${kind.name}');
            });
      }

      await poll(1);
      expect(calls, isEmpty);
      expect(delivery.shown, isEmpty);
      await poll(2);
      await poll(2);
      expect(
          calls,
          unorderedEquals([
            if (mode != 'hidden') ...[
              (_owner.uid, NotificationKind.comments),
              (_owner.uid, NotificationKind.mentions)
            ]
          ]));
      expect(
          delivery.shown.map((n) => (n.kind, n.count)),
          unorderedEquals([
            (NotificationKind.comments, 2),
            (NotificationKind.mentions, 3),
            (NotificationKind.likes, 2)
          ]));
      for (final notice in delivery.shown) {
        final detailed =
            mode == 'visible' && notice.kind != NotificationKind.likes;
        expect(
            notice.senderTitle, detailed ? 'From ${notice.kind.name}' : null);
        expect(notice.messagePreview,
            detailed ? 'Body ${notice.kind.name}' : null);
        expect(notice.chatId, isNull);
      }
    });
  }

  test(
      'Android groups by kind, prefixes multi-message chats only and falls back to localized counts',
      () async {
    const channel = MethodChannel('dexterous.com/flutter/local_notifications');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final shown = <Map>[];
    final previous = debugDefaultTargetPlatformOverride;
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = previous;
    });
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'show') shown.add(call.arguments as Map);
      if (call.method == 'getNotificationAppLaunchDetails')
        return {'notificationLaunchedApp': false};
      return true;
    });
    final s = AppLocalizationsEn();
    final platform = NotificationPlatform(localizations: () async => s);
    for (final (kind, count, id, sender, title, body) in [
      (_dm, 3, '7', 'Ada', 'Ada', '[3] Hello'),
      (_group, 1, '9', 'Team', 'Team', 'Hello'),
      (NotificationKind.comments, 3, null, 'Lee', 'Lee', 'Hello'),
      (_dm, 2, null, null, s.notificationDirect, s.notificationUnreadCount(2)),
      (
        NotificationKind.followers,
        5,
        null,
        null,
        s.notificationFollowers,
        s.notificationFollowerCount(5)
      )
    ]) {
      final notice = NotificationNotice(
          epoch: _epoch,
          kind: kind,
          id: 42,
          count: count,
          version: 1,
          chatId: id,
          senderTitle: sender,
          messagePreview: 'Hello');
      await platform.show(notice);
      final args = shown.single;
      expect((args['title'], args['body']), (title, body));
      expect((args['platformSpecifics'] as Map)['groupKey'],
          'weibo.group.${kind.name}');
      expect(args['payload'], notice.encode());
      expect(args['payload'], isNot(contains('Hello')));
      shown.clear();
    }
  });

  testWidgets('hide details switch persists its value and refreshes the row',
      (tester) async {
    await tester.runAsync(() async {
      final store = await _store();
      final changed = Completer<void>();
      final settings = NotificationSettings(
          store: store,
          delivery: TestDelivery(),
          onChanged: () async {
            changed.complete();
          });
      try {
        await settings.refresh();
        await tester.pumpWidget(MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates
          ],
          home: NotificationSettingsPage(settings: settings),
        ));
        await tester.pumpAndSettle();
        final label = AppLocalizationsEn().notificationHideDetails;
        final row = find.widgetWithText(AppSwitchRow, label);
        await tester.scrollUntilVisible(row, 250,
            scrollable: find.byType(Scrollable).first);
        await tester.pumpAndSettle();
        expect(tester.widget<AppSwitchRow>(row).value, isFalse);
        await tester.tap(find.text(label));
        await changed.future.timeout(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        expect((await store.read()).hideDetails, isTrue);
        expect(tester.widget<AppSwitchRow>(row).value, isTrue);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        settings.dispose();
        await store.close();
      }
    });
  });

  test(
      'tap payloads preserve chat routing and reject malformed or misplaced chat IDs',
      () {
    for (final kind in _chats) {
      final tap = NotificationTap(_epoch, kind,
          version: 17, chatId: '123', isRequest: kind == _dm, titleText: 'Lee');
      final parsed = NotificationTap.parse(tap.encode())!;
      expect((
        parsed.epoch,
        parsed.kind,
        parsed.version,
        parsed.chatId,
        parsed.isRequest,
        parsed.titleText
      ), (
        _epoch,
        kind,
        17,
        '123',
        kind == _dm,
        'Lee'
      ));
    }
    for (final id in ['abc', '12x', '0', '-7', '']) {
      expect(
          NotificationTap.parse(
              NotificationTap(_epoch, _dm, version: 1, chatId: id).encode()),
          isNull);
    }
    for (final kind
        in NotificationKind.values.where((k) => !_chats.contains(k))) {
      expect(
          NotificationTap.parse(
              NotificationTap(_epoch, kind, version: 1, chatId: '7').encode()),
          isNull);
      expect(
          NotificationTap.parse(
                  NotificationTap(_epoch, kind, version: 1).encode())!
              .kind,
          kind);
    }
    expect(
        NotificationTap.parse(
            const NotificationTap(_epoch, _dm, version: 1, isRequest: true)
                .encode()),
        isNull);
  });

  test(
      'runtime dispatches the full request once and only for a verified current owner',
      () async {
    final store = await _store();
    final runtime = NotificationRuntime(
        store: store, delivery: TestDelivery(), scheduler: TestScheduler());
    addTearDown(runtime.dispose);
    final epoch = (await store.read()).epoch;
    final opened = <NotificationTap>[];
    Future<void> dispatch(String uid, String fingerprint,
        {bool current = true, int version = 7}) async {
      runtime.queueTap(NotificationTap(epoch, _dm,
          version: version, chatId: '8', isRequest: true, titleText: 'Lee'));
      await runtime.dispatchNotificationTap(
          verifiedUid: uid,
          verifiedFingerprint: fingerprint,
          current: () => current,
          open: opened.add);
    }

    await dispatch('99', _owner.fingerprint);
    await dispatch(_owner.uid, 'stale');
    await dispatch(_owner.uid, _owner.fingerprint, current: false, version: 6);
    expect(opened, isEmpty);
    await dispatch(_owner.uid, _owner.fingerprint);
    await dispatch(_owner.uid, _owner.fingerprint);
    final tap = opened.single;
    expect((
      tap.epoch,
      tap.kind,
      tap.version,
      tap.chatId,
      tap.isRequest,
      tap.titleText
    ), (
      epoch,
      _dm,
      7,
      '8',
      true,
      'Lee'
    ));
    expect(runtime.pendingTap.value, isNull);
  });
}
