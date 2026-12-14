import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:flutterweibo/messages/notifications/background_check_record.dart';
import 'package:flutterweibo/messages/notifications/notification_store.dart';
import 'package:flutterweibo/messages/notifications/notification_types.dart';

void main() {
  late Directory dir;
  late String path;
  late DateTime now;
  late NotificationStore store;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('background-checks-');
    path = '${dir.path}/state.db';
    now = DateTime.utc(2026, 11, 28, 10);
    store = NotificationStore(path: path, now: () => now);
  });
  tearDown(() async {
    await store.close();
    await dir.delete(recursive: true);
  });

  test('records real milestones once, survives restart and omits credentials',
      () async {
    await store.bind(const NotificationIdentity(
        uid: '123',
        fingerprint: 'secret-fingerprint',
        userAgent: 'private-agent'));
    final handle =
        await store.beginBackgroundCheck(version: '1.2.3', build: '4');
    expect((await store.backgroundChecks()).single.state,
        BackgroundCheckState.running);
    await store.updateBackgroundCheck(
        handle, const BackgroundCheckProgress(readSucceeded: true));
    now = now.add(const Duration(seconds: 2));
    await store.finishBackgroundCheck(
        handle,
        BackgroundCheckState.checked,
        BackgroundCheckReason.none,
        const BackgroundCheckProgress(
            readSucceeded: true, persisted: true, notificationsSubmitted: 1));
    await store.updateBackgroundCheck(
        handle, const BackgroundCheckProgress(notificationFailures: 6));
    await store.finishBackgroundCheck(handle, BackgroundCheckState.failed,
        BackgroundCheckReason.network, const BackgroundCheckProgress());
    await store.close();
    store = NotificationStore(path: path, now: () => now);
    final record = (await store.backgroundChecks()).single;
    expect(record.state, BackgroundCheckState.checked);
    expect(record.readSucceeded && record.persisted, isTrue);
    expect(record.notificationsSubmitted, 1);
    expect(record.notificationFailures, 0);
    expect(record.finishedAtMs! - record.startedAtMs, 2000);
    final exported = jsonEncode(record.toReportJson());
    expect(exported, contains('1.2.3'));
    for (final secret in [
      'secret-fingerprint',
      'private-agent',
      'epoch',
      'uid',
      'Cookie'
    ]) {
      expect(exported, isNot(contains(secret)));
    }
  });

  test('history is current-epoch only and globally capped at32 for7 days',
      () async {
    for (var i = 0; i < 40; i++) {
      await store.beginBackgroundCheck();
      now = now.add(const Duration(seconds: 1));
    }
    expect(await store.backgroundChecks(), hasLength(32));
    await store.bind(const NotificationIdentity(
        uid: '2', fingerprint: 'other', userAgent: 'agent'));
    expect(await store.backgroundChecks(), isEmpty);
    final old = await store.beginBackgroundCheck();
    await store.setEnabled(true);
    await store.finishBackgroundCheck(
        old,
        BackgroundCheckState.checked,
        BackgroundCheckReason.none,
        const BackgroundCheckProgress(readSucceeded: true, persisted: true));
    expect(await store.backgroundChecks(), isEmpty);
    await store.beginBackgroundCheck();
    now = now.add(const Duration(days: 8));
    expect(await store.backgroundChecks(), isEmpty);
  });

  test(
      'schema3 upgrades without losing login, baseline or pending notification',
      () async {
    final db = await openDatabase(path, version: 3, onCreate: (db, _) async {
      await db.execute(
          'CREATE TABLE config(id INTEGER PRIMARY KEY,json TEXT NOT NULL,lease TEXT,expires INTEGER NOT NULL DEFAULT 0)');
      await db.execute(
          'CREATE TABLE counters(kind TEXT PRIMARY KEY,count INTEGER NOT NULL)');
      await db.execute(
          'CREATE TABLE outbox(id INTEGER PRIMARY KEY,epoch TEXT NOT NULL,kind TEXT NOT NULL,count INTEGER NOT NULL,version INTEGER NOT NULL)');
      await db.execute('CREATE TABLE retired(id INTEGER PRIMARY KEY)');
      await db.execute(
          'CREATE TABLE tap_receipts(epoch TEXT,kind TEXT,version INTEGER,atMs INTEGER,PRIMARY KEY(epoch,kind,version))');
      await db.insert('config', {
        'id': 1,
        'json': jsonEncode(const NotificationPreferences(
                epoch: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
                idBase: 8,
                enabled: true,
                identity: NotificationIdentity(
                    uid: '1', fingerprint: 'private', userAgent: 'agent'))
            .toJson())
      });
      await db.insert('counters', {'kind': 'comments', 'count': 2});
      await db.insert('outbox', {
        'id': 8,
        'epoch': 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
        'kind': 'comments',
        'count': 3,
        'version': 1
      });
    });
    await db.close();
    expect((await store.read()).identity!.uid, '1');
    final lease = (await store.acquire())!;
    expect((await store.pending(lease)).single.count, 3);
    await store.observe(lease, {NotificationKind.comments: 2}, notify: true);
    expect((await store.pending(lease)).single.count, 3);
    await store.release(lease);
    await store.beginBackgroundCheck();
    expect(await store.backgroundChecks(), hasLength(1));
  });

  test('strict model rejects invented status and strips untrusted metadata',
      () {
    final raw = {
      'id': 'abcd',
      'startedAtMs': now.millisecondsSinceEpoch,
      'state': 'checked',
      'reason': 'none',
      'readSucceeded': true,
      'persisted': true,
      'notificationsSubmitted': 1,
      'notificationFailures': 0,
      'version': 'secret-token',
      'build': 'URL',
      'cookie': 'secret',
    };
    final record = BackgroundCheckRecord.fromJson(raw)!;
    expect(record.version, 'unknown');
    expect(jsonEncode(record.toReportJson()), isNot(contains('secret')));
    expect(
        BackgroundCheckRecord.fromJson({...raw, 'state': 'anything'}), isNull);
    expect(
        BackgroundCheckRecord.fromJson(
            {...raw, 'notificationsSubmitted': 1000}),
        isNull);
  });
}
